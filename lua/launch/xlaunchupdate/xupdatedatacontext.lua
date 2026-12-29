----------------------------------------------------------------------------------------------------
-- XUpdateDataContext.lua
-- description: 模块更新数据容器，管理索引表、文件信息、下载列表及大小统计
-- Created by liang qian
-- --------------------------------------------------------------------------------------------------

local CsLog = CS.XLog
local CsFile = CS.System.IO.File
local CsDirectory = CS.System.IO.Directory
local CsFileWriteAllBytes = CsFile.WriteAllBytes
local CsInfo = CS.XInfo
local stringSub = string.sub
local StringFormat = string.format

local XFileInfoSizeIndex = XLaunchConst.XFileInfoSizeIndex
local XFileInfoFlagIndex = XLaunchConst.XFileInfoFlagIndex
local NativeMsgpackDecode = CS.XRemoteConfig.IsCMessagePack and xlua and xlua.msgpack_decode

-- 包内文件集合快照头标记：只持久化包内(flag==0)文件名集合，替代整包索引二进制
local PackageSetMagic = "XPKGSET1"

-- region 索引解析缓存
-- 同一次启动内跨模块管理器复用解码结果(如ExecuteTempFile与主更新流程重复解析同一index),
-- 以文件修改时间做失效key: 文件被替换/移动后mtime变化自然miss
local IndexParseCache = {}
local IndexParseCacheSize = 0
local IndexParseCacheLimit = 12

-- 读取并解码index资源包(带缓存), 失败返回nil
---@param indexPath string 索引文件路径
---@return table|nil indexFile msgpack解码后的原始数组
local function LoadIndexAsset(indexPath)
    local ok, lastWriteTime = pcall(CsFile.GetLastWriteTimeUtc, indexPath)
    local ticks
    if ok and lastWriteTime then
        ticks = lastWriteTime.Ticks
    end
    if ticks then
        local entry = IndexParseCache[indexPath]
        if entry and entry.ticks == ticks then
            return entry.indexFile
        end
    end

    local assetBundle = CS.UnityEngine.AssetBundle.LoadFromFile(indexPath)
    if assetBundle and assetBundle:Exist() then
        local assetName = assetBundle:GetAllAssetNames()[0]
        local asset = assetBundle:LoadAsset(assetName, typeof(CS.UnityEngine.TextAsset))
        -- 解码耗时统计(仅慢解码打点, 用于定位"解析慢"瓶颈)
        local decodeStartTime = CS.UnityEngine.Time.realtimeSinceStartup
        -- 优先C#原生解码(快, 大索引可提速一个数量级), 失败回退纯Lua解码
        local indexFile
        if NativeMsgpackDecode then
            local ok, fastResult = pcall(NativeMsgpackDecode, asset.bytes, 1)
            if ok and fastResult ~= nil then
                indexFile = fastResult
            end
        end
        if indexFile == nil then
            indexFile = XMessagePack.Decode(asset.bytes)
        end
        local decodeCost = CS.UnityEngine.Time.realtimeSinceStartup - decodeStartTime
        CsLog.Debug(StringFormat("[XUpdateDataContext] LoadIndexAsset decode %s cost %.2fs", indexPath, decodeCost))
        assetBundle:Unload(true)
        if ticks then
            -- 超限整体清空, 最坏情况损失一次解码
            if IndexParseCacheSize >= IndexParseCacheLimit then
                IndexParseCache = {}
                IndexParseCacheSize = 0
            end
            if not IndexParseCache[indexPath] then
                IndexParseCacheSize = IndexParseCacheSize + 1
            end
            IndexParseCache[indexPath] = { ticks = ticks, indexFile = indexFile }
        end
        return indexFile
    end
    return nil
end

-- 清空索引解析缓存(进入游戏前调用, 释放解码表内存)
local function ClearIndexParseCacheImpl()
    IndexParseCache = {}
    IndexParseCacheSize = 0
end
-- endregion

local XLaunchDlcManager = require("XLaunchDlcManager")
require("XLaunchCommon/XMessagePack")

---@class XPatchInfo
---@field FileName string 文件名
---@field OldVersion string 旧版本号
---@field NewVersion string 新版本号
---@field Size number 大小
---@field Sha1 string SHA1值

---@class XUpdateDataContext
---@field New fun(...): XUpdateDataContext 创建对象
---@field _BaseDownloadSize number 基础下载大小
---@field _TotalDownloadSize number 总下载大小
---@field _TotalABFileSize number 总文件大小
---@field _PatchFileCount number Patch文件数量
---@field _PathToInfo table<string, CS.XFileInfo> 路径到文件信息映射
---@field _NeedDownloadAbMap table<string, CS.XFileInfo> 需要下载的AB文件映射
---@field _NeedDownloadPatchMap table<string, XPatchInfo> 需要下载的Patch文件映射
local XUpdateDataContext = XLaunchConst.CreateMetaTable("XUpdateDataContext")

function XUpdateDataContext:Ctor()
    self._BaseDownloadSize = 0
    self._TotalDownloadSize = 0
    self._TotalABFileSize = 0
    self._AbFileCount = 0
    self._PatchFileCount = 0
    self._NeedDownloadPatchMap = {}
    self._NeedDownloadAbMap = {}
    self._NeedPatchMap = {}
end

-- region Index 读写

-- 读取Index文件
---@param indexPath string Index文件路径
---@param isDlcBuild? boolean 是否是DLC构建
---@return table<string, CS.XFileInfo>|nil indexTable
---@return table<string, CS.XFileInfo>|nil dlcIndexTable
function XUpdateDataContext:LoadIndexTable(indexPath, isDlcBuild)
    if CS.XResourceManager.NeedLaunchTest and not CsFile.Exists(indexPath) then return {} end

    CsLog.Debug(StringFormat("[Download] LoadIndexTable: %s", indexPath))
    local indexFile = LoadIndexAsset(indexPath)
    if indexFile then
        if isDlcBuild then
            return indexFile[1], indexFile[2], indexFile[4], indexFile[5], indexFile[6]
        else
            return indexFile[1]
        end
    end
    return nil
end

-- 根据包内索引构建包内文件集合（flag == 0 表示随包携带）
---@param indexTable table<string, CS.XFileInfo> 包内索引表
---@return table<string, boolean> nameSet 包内文件名集合
function XUpdateDataContext:_BuildPackageNameSet(indexTable)
    local nameSet = {}
    for fileName, info in pairs(indexTable) do
        if info[XFileInfoFlagIndex] == 0 then
            nameSet[fileName] = true
        end
    end
    return nameSet
end

-- 判断两个文件名集合是否完全一致
---@param setA table<string, boolean>
---@param setB table<string, boolean>
---@return boolean
function XUpdateDataContext:_IsSameNameSet(setA, setB)
    local count = 0
    for fileName in pairs(setA) do
        if not setB[fileName] then return false end
        count = count + 1
    end
    for _ in pairs(setB) do
        count = count - 1
    end
    return count == 0
end

-- 读取包内文件集合快照（换包比对的数据源）
-- 快照格式：msgpack([magic, buildNumber, count]) + msgpack([名字1, 名字2, ...])
-- 未换包时只解析头部，不解析名字数组；旧版全量二进制快照在此做一次性迁移
---@param snapshotPath string 快照路径(origin_index)
---@return table<string, boolean>|nil originSet 旧包内文件集合（仅换包时非空）
---@return boolean dirty 快照需要重写
---@return boolean legacy 快照为旧版整包二进制（需要集合相等性比对）
function XUpdateDataContext:_ReadPackageSetSnapshot(snapshotPath)
    if not CsFile.Exists(snapshotPath) then
        return nil, true, false -- 首次安装：无旧包数据，后续落盘当前包集合
    end

    local ok, bytes = pcall(CsFile.ReadAllBytes, snapshotPath)
    if not ok or type(bytes) ~= "string" or #bytes == 0 then
        return nil, true, false -- 快照损坏：按首次安装处理并重写
    end

    -- 新格式：先解析头部，BuildNumber 一致说明未换包，名字数组直接跳过
    local okHeader, header, headerPos = pcall(XMessagePack.Decode, bytes, 1)
    if okHeader and type(header) == "table" and header[1] == PackageSetMagic then
        if tostring(header[2]) == tostring(CsInfo.BuildNumber) then
            return nil, false, false
        end
        local okNames, namesArray = pcall(XMessagePack.Decode, bytes, headerPos)
        if not okNames or type(namesArray) ~= "table" then
            return nil, true, false
        end
        local originSet = {}
        for i = 1, #namesArray do
            originSet[namesArray[i]] = true
        end
        return originSet, true, false
    end

    -- 旧格式：整包索引原始二进制，解码提取包内文件集合（仅升级后首次运行发生）
    local okIndex, oldIndexFile = pcall(XMessagePack.Decode, bytes, 1)
    if not okIndex or type(oldIndexFile) ~= "table" or type(oldIndexFile[1]) ~= "table" then
        return nil, true, false
    end
    return self:_BuildPackageNameSet(oldIndexFile[1]), true, true
end

-- 读取Index文件并做换包比对
-- 不再存储/比对整包索引二进制，只持久化包内(flag==0)文件名集合：
-- 1. 快照只保留名字，体积约为原索引二进制的 1/10 ~ 1/30
-- 2. 未换包时只读快照头部，不解析旧索引，也不占用旧索引表内存
-- 3. 换包判断由 BuildNumber 完成，旧包数据仅在真正换包时解析
---@param indexPath string 包内Index文件路径
---@param snapshotPath string 快照保存路径(origin_index)
---@param tempPath string 快照临时路径(temp_index)
---@return table<string, CS.XFileInfo>|nil packageIndexTable 当前包索引表
---@return table<string, boolean>|nil originSet 旧包内文件集合（换包时非空）
function XUpdateDataContext:LoadIndexTableAndCheck(indexPath, snapshotPath, tempPath)
    if CS.XResourceManager.NeedLaunchTest and not CsFile.Exists(indexPath) then return {} end

    CsLog.Debug(StringFormat("[Download] LoadIndexTable: %s", indexPath))
    local indexFile = LoadIndexAsset(indexPath)
    if not indexFile then
        return nil
    end
    local packageIndexTable = indexFile[1]

    local originSet, dirty, legacy = self:_ReadPackageSetSnapshot(snapshotPath)
    if dirty then
        -- 记录当前包内集合，VersionUpdate 落盘时写入新格式快照
        self._PackageNameSet = self:_BuildPackageNameSet(packageIndexTable)
        self._PackageSnapshotDirty = true
        -- 旧格式迁移：集合一致说明仍是同一个包（如开发期热更代码），不算换包
        if legacy and originSet and self:_IsSameNameSet(originSet, self._PackageNameSet) then
            originSet = nil
        end
        -- 旧格式快照(整包索引二进制, 11MB级)解码耗时6s+, 且VersionUpdate可能因下载流程中断
        -- 永远走不到, 导致每次启动都重复解码; 这里在解码完成后立即落盘新格式快照,
        -- 迁移成本严格一次性, 后续启动只读头部几十字节
        if legacy then
            self:SavePackageSetSnapshot(snapshotPath, tempPath)
        end
    end
    return packageIndexTable, originSet
end

-- 保存包内文件集合快照（先写临时文件再移动，避免写入中断损坏快照）
---@param snapshotPath string 快照保存路径(origin_index)
---@param tempPath string 快照临时路径(temp_index)
function XUpdateDataContext:SavePackageSetSnapshot(snapshotPath, tempPath)
    local nameSet = self._PackageNameSet
    if not nameSet or not self._PackageSnapshotDirty then return end

    xpcall(function()
        local namesArray = {}
        local index = 0
        for fileName in pairs(nameSet) do
            index = index + 1
            namesArray[index] = fileName
        end
        local header = { PackageSetMagic, tostring(CsInfo.BuildNumber), index }
        local payload = XMessagePack.Encode(header) .. XMessagePack.Encode(namesArray)

        -- 统一走C# Unicode API：Lua io.open按ANSI代码页解释路径，中文路径会打不开，
        -- 且XLua中lua字符串与C# byte[]按原始字节隐式转换，与读取侧ReadAllBytes严格互逆
        local ok, err = pcall(CsFileWriteAllBytes, tempPath, payload)
        if not ok then
            CsLog.Error(StringFormat("[XUpdateDataContext] SavePackageSetSnapshot write fail: %s", tostring(err)))
            return
        end

        if CsFile.Exists(snapshotPath) then
            CsFile.Delete(snapshotPath)
        end
        CsFile.Move(tempPath, snapshotPath)
        self._PackageSnapshotDirty = false
    end, function(err)
        CsLog.Error("[XUpdateDataContext] SavePackageSetSnapshot error: " .. tostring(err))
    end)
end

-- 清空索引解析缓存(进入游戏前调用, 释放解码表内存)
function XUpdateDataContext.ClearIndexParseCache()
    ClearIndexParseCacheImpl()
end

-- endregion

-- region PathToInfo

-- 初始化路径到文件信息映射
-- @param indexMap table<string, CS.XFileInfo> 索引表
function XUpdateDataContext:SetFileInfo(indexMap)
    self._PathToInfo = indexMap
end

---@param fileName string
---@return CS.XFileInfo|nil
function XUpdateDataContext:GetFileInfoByPath(fileName)
    return self._PathToInfo[fileName]
end

---@return table<string, CS.XFileInfo>
function XUpdateDataContext:GetFileInfos()
    return self._PathToInfo
end

-- endregion

-- 获取asset是不是基础包
---@param fileName string
---@return boolean
function XUpdateDataContext:IsBaseAsset(fileName)
    return not XLaunchDlcManager.IsDlcAsset(fileName)
        or self:IsBaseRelative(fileName)
end

-- region DownloadAbMap

-- 获取下载Ab列表
---@return table<string, CS.XFileInfo>
function XUpdateDataContext:GetDownloadABMap()
    return self._NeedDownloadAbMap
end

-- 清空下载Ab列表
function XUpdateDataContext:ClearDownloadABMap()
    self._NeedDownloadAbMap = {}
end

-- 添加下载Ab列表
---@param fileName string
function XUpdateDataContext:AddDownloadABMap(fileName, skipCheck)
    if self._NeedDownloadAbMap[fileName] then return end

    local info = self:GetFileInfoByPath(fileName)
    -- 下载过了就跳过
    if not skipCheck and self:IsDownloadFile(fileName) then return end

    -- 缓存
    self._NeedDownloadAbMap[fileName] = info

    -- 大小计算
    local size = info[XFileInfoSizeIndex]
    self._TotalDownloadSize = self._TotalDownloadSize + size
    if self:IsBaseAsset(fileName) then
        self._BaseDownloadSize = self._BaseDownloadSize + size
    end
    self._TotalABFileSize = self._TotalABFileSize + size
    self._AbFileCount = self._AbFileCount + 1
end

-- 删除下载Ab列表（基础包不会移除）
---@param fileName string
function XUpdateDataContext:RemoveDownloadABMap(fileName)
    local info = self._NeedDownloadAbMap[fileName]
    if not info then return end

    self._NeedDownloadAbMap[fileName] = nil

    -- 减去下载大小
    local size = info[XFileInfoSizeIndex]
    self._TotalDownloadSize = self._TotalDownloadSize - size
    if self:IsBaseAsset(fileName) then
        self._BaseDownloadSize = self._BaseDownloadSize - size
    end
    self._TotalABFileSize = self._TotalABFileSize - size
    self._AbFileCount = self._AbFileCount - 1
end

-- endregion

-- region DownloadPatchMap

-- 获取下载Patch列表
---@return table<string, XPatchInfo>
function XUpdateDataContext:GetDownloadPatchMap()
    return self._NeedDownloadPatchMap
end

function XUpdateDataContext:GetPatchMap()
    return self._NeedPatchMap
end

-- 添加下载Patch列表
---@param fileName string
---@param info table
function XUpdateDataContext:AddDownloadPatchMap(fileName, info)
    local infoDetail = self:GetFileInfoByPath(fileName)
    local isDownloaded = self:IsDownloadFile(fileName .. ".patch")

    if not isDownloaded and not self._NeedDownloadPatchMap[fileName] then
        self._NeedDownloadPatchMap[fileName] = info
        -- Patch 文件大小在构建列表时未知，暂不计入下载总量
        local size = info.Size
        self._TotalDownloadSize = self._TotalDownloadSize + size
        if self:IsBaseAsset(fileName) then
            self._BaseDownloadSize = self._BaseDownloadSize + size
        end

        -- ab size(下载后应用需要的空间)
        local size = infoDetail[XFileInfoSizeIndex]
        self._TotalABFileSize = self._TotalABFileSize + size
        self._PatchFileCount = self._PatchFileCount + 1
    end

    local isPatched = self:IsPatchFile(fileName)
    if not isPatched and not self._NeedPatchMap[fileName] then
        self._NeedPatchMap[fileName] = info
    end
end

-- 删除下载Patch列表
---@param fileName string
function XUpdateDataContext:RemoveDownloadPatchMap(fileName)
    self._NeedPatchMap[fileName] = nil

    local info = self._NeedDownloadPatchMap[fileName]
    if not info then return end

    local size = info.Size
    self._TotalDownloadSize = self._TotalDownloadSize - size
    if self:IsBaseAsset(fileName) then
        self._BaseDownloadSize = self._BaseDownloadSize - size
    end
    self._NeedDownloadPatchMap[fileName] = nil

    local info = self:GetFileInfoByPath(fileName)
    local size = info[XFileInfoSizeIndex]
    self._TotalABFileSize = self._TotalABFileSize - size
    self._PatchFileCount = self._PatchFileCount - 1
end

-- endregion

-- region 大小统计

-- 获取基础包下载大小
---@return number
function XUpdateDataContext:GetBaseDownloadSize()
    return self._BaseDownloadSize
end

-- 获取全量包下载大小
---@return number
function XUpdateDataContext:GetTotalDownloadSize()
    return self._TotalDownloadSize
end

-- 获取下载所需的Ab文件大小（patch下载也要统计合并后的文件大小）
---@return number
function XUpdateDataContext:GetTotalABFileSize()
    return self._TotalABFileSize
end

-- 获取Patch文件数量
---@return number
function XUpdateDataContext:GetPatchFileCount()
    return self._PatchFileCount
end

function XUpdateDataContext:SetUpdateCheckTable(checkTable)
    self._UpdateCheckTable = checkTable
end

function XUpdateDataContext:GetUpdateCheckTable()
    return self._UpdateCheckTable
end

function XUpdateDataContext:IsBaseRelative(fileName)
    if not self._UpdateCheckTable then return false end
    return self._UpdateCheckTable[fileName]
end

-- endregion

-- region 下载缓存

-- 获取已下载缓存
---@return table<string, boolean>
function XUpdateDataContext:GetDownloadedCache()
    return self._DownloadCache or XLaunchConst.EmptyTable
end

-- 读取下载缓存（二进制分批读取，旧文本缓存自动迁移）
---@param cacheFilePath string 缓存文件路径
function XUpdateDataContext:ReadDownloadCache()
    self._DownloadCount = 0
    self._DownloadCache = {}
    if CsDirectory.Exists(self._DownloadABPath) then
        local localFileList = CS.XFileTool.GetFileNames(self._DownloadABPath)
        for i = 0, localFileList.Count - 1 do
            self._DownloadCount = self._DownloadCount + 1
            self._DownloadCache[localFileList[i]] = true
        end
    end
    if CsDirectory.Exists(self._DownloadPatchPath) then
        local localFileList = CS.XFileTool.GetFileNames(self._DownloadPatchPath)
        for i = 0, localFileList.Count - 1 do
            self._DownloadCount = self._DownloadCount + 1
            self._DownloadCache[localFileList[i]] = true
        end
    end
end

-- 写入下载缓存
---@param finishName string 下载完成的文件名
function XUpdateDataContext:WriteDownloadCache(finishName, isSkipWrite)
    if not self._DownloadCache then
        self._DownloadCache = {}
        self._DownloadCount = 0
    end
    local fileName = XLaunchConst.GetFileName(finishName)
    local isPatch = true
    if stringSub(fileName, -6) ~= ".patch" then
        isPatch = false
        XLaunchDlcManager.WriteDownloadCache(fileName, true, true)
    end

    if self._DownloadCache[fileName] then return end
    self._DownloadCount = self._DownloadCount + 1
    self._DownloadCache[fileName] = true
end

-- 记录cache [弃用]
function XUpdateDataContext:WriteTempDownloadCache()
end

---@param cacheFilePath string 缓存文件路径
function XUpdateDataContext:ReadPatchCache()
    self._PatchCache = {}
    if not self._CacheFilePatchPath or not CsFile.Exists(self._CacheFilePatchPath) then
        return
    end
    local content = XLaunchConst.ReadAllText(self._CacheFilePatchPath)
    local contentList = XLaunchConst.Split(content, "\n")
    for _, name in ipairs(contentList) do
        self._PatchCache[name] = true
    end
end

-- 写入下载缓存
---@param finishName string 下载完成的文件名
function XUpdateDataContext:WritePatchCache(finishName)
    if not self._PatchCache then
        self._PatchCache = {}
    end
    local fileName = XLaunchConst.GetFileName(finishName)
    if self._PatchCache[fileName] then return end

    self._PatchCache[fileName] = true
    XLaunchConst.WriteAllText(self._CacheFilePatchPath, fileName .. "\n", "a")
end

-- 获取下载缓存数量
---@return number
function XUpdateDataContext:GetDownloadCacheCount()
    return self._DownloadCount or 0
end

-- 设置缓存文件路径
---@param path string
function XUpdateDataContext:SetCacheFilePath(moduleUpdateInfo)
    self._CacheFilePatchPath = moduleUpdateInfo:GetCacheFilePatchPath()
    if moduleUpdateInfo:IsPredownloadDownloadStatus() then
        self._DownloadABPath = moduleUpdateInfo:GetPredownloadAbPath()
        self._DownloadPatchPath = moduleUpdateInfo:GetPredownloadPatchPath()
    else
        self._DownloadABPath = moduleUpdateInfo:GetDownloadAbFilePath()
        self._DownloadPatchPath = moduleUpdateInfo:GetDownloadPatchFilePath()
    end
end

-- 判断是否已下载过该文件
---@param fileName string
---@return boolean
function XUpdateDataContext:IsDownloadFile(fileName)
    if not self._DownloadCache then return false end
    return self._DownloadCache[fileName]
end

-- 判断是否已下载过该patch文件
function XUpdateDataContext:IsPatchFile(fileName)
    if not self._PatchCache then return false end
    return self._PatchCache[fileName]
end

-- 清除所有缓存
function XUpdateDataContext:ClearCache()
    xpcall(function()
        if self._CacheFilePatchPath then
            if CsFile.Exists(self._CacheFilePatchPath) then
                CsFile.Delete(self._CacheFilePatchPath)
            end
        end
    end, function(err)
        CsLog.Error(err)
    end)
end

-- endregion

-- 清理数据
function XUpdateDataContext:Clear()
    self._DownloadCache = nil
    self._PatchCache = nil
    -- 注意：不清理 _TempOutputList/_TempOutputCount，保持旧版 _TempOutput 语义——
    -- 攒批内容需要跨 Clear 存活，等待 WriteTempDownloadCache 统一落盘，否则会丢记录
    self._PackageNameSet = nil
    self._PackageSnapshotDirty = false

    self._PathToInfo = nil
    self._NeedDownloadPatchMap = {}
    self._NeedDownloadAbMap = {}
    self._NeedPatchMap = {}
    self._BaseDownloadSize = 0
    self._TotalDownloadSize = 0
    self._TotalABFileSize = 0
    self._AbFileCount = 0
    self._PatchFileCount = 0
end

return XUpdateDataContext
