local UnityPlayerPrefs = CS.Haru.Sqlite.Storage.PlayerPrefs
local KEY_LAUNCH_DOWNLOAD_RECORD = "KEY_LAUNCH_DOWNLOAD_RECORD"
local KEY_REMOVE_RESID_LIST = "KEY_REMOVE_RESID_LIST"
local KEY_DOWNLOADED = "KEY_DOWNLOADED"

local HAS_SELECT_DOWNLOAD_PART_KEY = "HAS_SELECT_DOWNLOAD_PART_KEY_V7"
local HAS_SELECT_ALL_DOWNLOAD_KEY = "HAS_SELECT_ALL_DOWNLOAD_KEY"
local IS_SELECT_WIFI_AUTO_DOWNLOAD = "IS_SELECT_WIFI_AUTO_DOWNLOAD" --是否选中wifi自动下载
local IS_SELECT_WIFI_AUTO_DOWNLOAD_MAINLINE = "IS_SELECT_WIFI_AUTO_DOWNLOAD_MAINLINE"
local KEY_UNINSTALLED_RESID_LIST = "KEY_UNINSTALLED_RESID_LIST" -- 新增Key
local KEY_SUBPACKAGE_FINISHED = "KEY_SUBPACKAGE_FINISHED_" -- 分包下载完成状态
local KEY_SUBPACKAGE_ACTIVE = "KEY_SUBPACKAGE_ACTIVE_" -- 分包激活状态（用户意图）
local KEY_RES_DOWNLOAD_REQUEST = "KEY_RES_DOWNLOAD_REQUEST_" -- 玩家主动下载该Res的记录，供卸载时保护共享文件
local KEY_SUBPACKAGE_SKIP_AUTO_COMPLETE = "KEY_SUBPACKAGE_SKIP_AUTO_COMPLETE_" -- 分包跳过热更自动补全标记
local CsLog = CS.XLog

local stringSub = string.sub

-- 未开始下载
local STATE_DEFAULT = 0
-- 已开始（选择）下载
local STATE_START = 1

---@class XLaunchDlcManager 分包资源-启动管理类
local M = {}
local XLaunchDlcManager = M
local NeedLaunchTest = CS.XResourceManager.NeedLaunchTest
-- M.OpenLog = true

-- local DlcIdList = {}

-- 热更时已选择的下载 (常驻)
local LaunchDownloadRecord = {}
 -- 已下载 (常驻)
local DownloadedDic = {}

-- 分包数据 (常驻)
local DlcIndexInfo = {}
-- 未下载过的ResId在热更时进行忽略
local DlcIgnoreDownloadIfNotDownload

-- 下载的本地文件缓存 (常驻)
local DownloadedMap = {}

local IsInit = false
-- 所有的DlcId均被标记已经下载了
local IsRecordAllDlcId = true
-- 进入游戏卸载
local SubIdMap = nil
-- ResId到SubId的映射 (分包数据常驻)
local ResId2SubIdMap = nil

require("XLaunchUpdate/XLaunchConst")
require("XLaunchUpdate/XLaunchUpdatePlatform")

-- --====启动逻辑接口 begin=====
-- M.Init = function(dlcIndexTable)
--     if IsInit then
--         return
--     end
--     IsInit = true

--     for dlcId, info in pairs(dlcIndexTable) do
--         table.insert(DlcIdList, dlcId)
--     end
    
--     for i, dlcId in pairs(DlcIdList) do
--         local value = UnityPlayerPrefs.GetInt(KEY_LAUNCH_DOWNLOAD_RECORD .. dlcId, STATE_DEFAULT)
--         LaunchDownloadRecord[dlcId] = value
--         if IsRecordAllDlcId and value == STATE_DEFAULT then
--             IsRecordAllDlcId = false
--         end
        
--         local downloadState = UnityPlayerPrefs.GetInt(KEY_DOWNLOADED .. dlcId, STATE_DEFAULT)
--         DownloadedDic[dlcId] = downloadState
--     end
--     CsLog.Debug("[DLC] dlc is all record = " .. tostring(IsRecordAllDlcId))
-- end

M.SetDownloadedMap = function(downloadedMap)
    -- local logTab = {}
    -- local count = 0
    -- for dlcId, need in pairs(downloadedMap) do
    --     count = count + 1
    --     table.insert(logTab, dlcId .. ":" .. tostring(need))
    -- end
    -- CsLog.Debug("[DLC] downloadedMap: count:" .. count ..", " .. tostring(table.concat(logTab, ";")))
    CsLog.Debug("[DLC] downloadedMap next:" .. tostring((next(downloadedMap))))
    DownloadedMap = downloadedMap
end

-- 目前仅游戏内以Traditional下载方式时调用
M.SetDownloadedFile = function(name, downloaded)
    -- DownloadedMap[name] = downloaded
    M.WriteDownloadCache(name, downloaded)
    -- CsLog.Debug("[DLC] SetDownloadedFile, downloaded:"..tostring(downloaded) .. ", file name " .. name)
end

M.SetDlcIndexInfo = function(dlcId, dlcIndexInfo) -- 记录size后即可丢弃
    DlcIndexInfo[dlcId] = dlcIndexInfo
end

M.IsNameDownloaded = function(name)
    return DownloadedMap[name]
end

-- 是否需要下载
M.CheckNeedDownload = function(dlcId, needShowSelect)
    if LaunchDownloadRecord[dlcId] == STATE_START then
        if needShowSelect then
            return false
        end
        return true
    end
    return false
end

-- 修正下载记录(仅本次)
M.FixDownloadedDlc = function(dlcId, downloaded)
    -- print(".. FixDownloadedDlc dlcId:" .. dlcId .. ", downloaded:" .. tostring(downloaded) .. "\n" .. debug.traceback())
    DownloadedDic[dlcId] = downloaded and STATE_START or STATE_DEFAULT
end

M.DoneDownloadInLaunch = function()
    for dlcId, v in pairs(LaunchDownloadRecord) do
        if v == STATE_START then
            DownloadedDic[dlcId] = STATE_START
            UnityPlayerPrefs.SetInt(KEY_DOWNLOADED .. dlcId, STATE_START)
        end
    end
end

M.HasDownloadedDlc = function(id)
    -- print("?? HasDownloadedDlc id:" .. id .. ", DownloadedDic[id]:" .. tostring(DownloadedDic[id]) .. "\n" .. debug.traceback())
    return DownloadedDic[id] == STATE_START
end

M.ClearAllSubIdMapRecord = function()
    if not SubIdMap then return end
    for subId, _ in pairs(SubIdMap) do
        M.SetSubPackageActive(subId, false)
    end
end

M.SetRemoveSubIdMapRecord = function(removeSubIdMap)
    if not SubIdMap then return end
    for subId, _ in pairs(SubIdMap) do
        if removeSubIdMap[subId] then
            M.SetSubPackageActive(subId, false)
        else
            M.SetSubPackageActive(subId, true)
        end
    end
end

-- region 7.0 覆盖安装主线迁移
local KEY_COVER_INSTALL_STORY_LAUNCH_RECORD_STATE_7_0 = "KEY_COVER_INSTALL_STORY_LAUNCH_RECORD_STATE_7_0"
local CoverInstallStoryState = {
    Unchecked = 0,
    PendingMark = 1,
    Processed = 2,
}

M.MigrateCoverInstallStoryLaunchRecord = function()
    local publishVersion = CS.XInfo.PublishVersion
    local isTargetVersion = publishVersion == "7.0" or string.match(publishVersion, "^7%.0%.") ~= nil
    if not isTargetVersion or not M.CheckSubpackageOpen() then
        return
    end

    -- 1. 扫描前按旧全包选择或 201～205 均有旧下载意图判一次，保存结果供重启沿用。
    local state = UnityPlayerPrefs.GetInt(KEY_COVER_INSTALL_STORY_LAUNCH_RECORD_STATE_7_0, CoverInstallStoryState.Unchecked)
    if state == CoverInstallStoryState.Unchecked then
        local buildNumber = CS.XInfo.BuildNumber
        local installedBuildNumber = UnityPlayerPrefs.GetString(XLaunchConst.BuildNumberKey, "")
        if installedBuildNumber == "" or buildNumber == "" or installedBuildNumber == buildNumber then
            return
        end

        local isEligible = true
        if not M.IsFullDownload() then
            for subId = 201, 205 do
                if not M.IsSubPackageActive(subId) then
                    isEligible = false
                    break
                end
            end
        end
        state = isEligible and CoverInstallStoryState.PendingMark or CoverInstallStoryState.Processed
        UnityPlayerPrefs.SetInt(KEY_COVER_INSTALL_STORY_LAUNCH_RECORD_STATE_7_0, state)
        UnityPlayerPrefs.Save()
    end
    if state ~= CoverInstallStoryState.PendingMark then
        return
    end

    -- 2. 按 Sub211 配置给未卸载的 Res 写通用标记，不等缺文件扫描；缺配置则留待下次打标。
    local subPackageStorage = CS.XLaunchManager.SubPackageTab
    if not subPackageStorage then
        return
    end
    local resIds = M.SplitResIds(subPackageStorage:GetValue("211"), true)
    if not next(resIds) then
        return
    end
    for resId in pairs(resIds) do
        if not M.HasUninstalledResId(resId) then
            M.SetLaunchDownloadRecord(resId)
        end
    end

    -- 3. 标记写完就和已处理状态一起保存，重启不再打标。
    UnityPlayerPrefs.SetInt(KEY_COVER_INSTALL_STORY_LAUNCH_RECORD_STATE_7_0, CoverInstallStoryState.Processed)
    UnityPlayerPrefs.Save()
end
-- endregion 7.0 覆盖安装主线迁移

M.SetAllLaunchDownloadRecord = function()
    local removeResIds = M.GetRemoveResIdsRecord()
    for resId, _ in pairs(DlcIndexInfo) do
        if not removeResIds[resId] then
            M.SetLaunchDownloadRecord(resId)
        end
    end
end

M.ClearAllLaunchDownloadRecord = function()
    for resId, _ in pairs(DlcIndexInfo) do
        M.ClearLaunchDownloadRecord(resId)
    end
end

-- 热更时选择下载策略
M.NeedShowSelect = function(appVer)
    if NeedLaunchTest then
        return true
    end

    if not M.CheckSubpackageOpen() then
        return false
    end

    --调整为只有新包才会弹
    return UnityPlayerPrefs.GetInt(HAS_SELECT_DOWNLOAD_PART_KEY, STATE_DEFAULT) == STATE_DEFAULT
end

M.DoneSelect = function(appVer)
    --调整为只有新包才会弹
    UnityPlayerPrefs.SetInt(HAS_SELECT_DOWNLOAD_PART_KEY, STATE_START)
    UnityPlayerPrefs.Save()
end

--- 是否是整包下载， 只记录玩家的选择选项
---@return boolean
--------------------------
M.IsFullDownload = function()
    local state = UnityPlayerPrefs.GetInt(HAS_SELECT_ALL_DOWNLOAD_KEY, STATE_DEFAULT)
    return state == STATE_START
end

M.SetIsFullDownload = function(isFullDownload)
    UnityPlayerPrefs.SetInt(HAS_SELECT_ALL_DOWNLOAD_KEY, isFullDownload and STATE_START or STATE_DEFAULT)
end

M.GetInitialDownloadExtra = function()
    local removeResIds = M.GetRemoveResIdsRecord()
    local subIdMap
    if not next(removeResIds) then
        subIdMap = XLaunchConst.EmptyTable
    else
        subIdMap = {}
        for resId in pairs(removeResIds) do
            local subId = ResId2SubIdMap[resId]
            if subId and not subIdMap[subId] then
                subIdMap[subId] = 1
            end
        end
    end
    local extra = {
        ["full"] = M.IsFullDownload() and 1 or 0,
        ["wifi"] = M.IsSelectWifiAutoDownload() and 1 or 0,
        ["subids"] = subIdMap,
    }
    return extra
end

M.IsAllDlcIdRecord = function()
    return IsRecordAllDlcId
end

-- 新增：记录已卸载的ResId
M.AddUninstalledResId = function(resId)
    if not resId then return end
    
    local str = UnityPlayerPrefs.GetString(KEY_UNINSTALLED_RESID_LIST, "")
    local dict = {}
    
    -- 解析旧数据防止重复
    for id in string.gmatch(str, "[^,]+") do
        dict[tonumber(id)] = true
    end
    
    if not dict[resId] then
        if str == "" then
            str = tostring(resId)
        else
            str = str .. "," .. tostring(resId)
        end
        UnityPlayerPrefs.SetString(KEY_UNINSTALLED_RESID_LIST, str)
        -- 立即保存，确保状态落地
        UnityPlayerPrefs.Save()
    end
end

-- 判断是否已经记录了该已卸载的 ResId
M.HasUninstalledResId = function(resId)
    if not resId then return false end
    
    local str = UnityPlayerPrefs.GetString(KEY_UNINSTALLED_RESID_LIST, "")
    if str == "" then return false end

    local targetId = tonumber(resId)
    for idStr in string.gmatch(str, "[^,]+") do
        if tonumber(idStr) == targetId then
            return true
        end
    end
    
    return false
end

-- 清除特定的已卸载 ResId 记录
M.RemoveUninstalledResId = function(resId)
    if not resId then return end
    
    local str = UnityPlayerPrefs.GetString(KEY_UNINSTALLED_RESID_LIST, "")
    if str == "" then return end

    local targetId = tonumber(resId)
    local idList = {}
    local isChanged = false

    -- 遍历并剔除目标 ID
    for idStr in string.gmatch(str, "[^,]+") do
        if tonumber(idStr) ~= targetId then
            table.insert(idList, idStr)
        else
            isChanged = true
        end
    end

    -- 如果发生了变化，重新拼接字符串并保存
    if isChanged then
        local newStr = table.concat(idList, ",")
        UnityPlayerPrefs.SetString(KEY_UNINSTALLED_RESID_LIST, newStr)
        UnityPlayerPrefs.Save()
        CsLog.Debug("[XLaunchDlcManager] RemoveUninstalledResId: " .. tostring(resId))
    end
end

M.ClearDownloadRecord = function(resId)
    if not resId or resId <= 0 then
        CsLog.Error("[XLaunchDlcManager] ClearDownloadRecord: resId 无效 -> " .. tostring(resId))
        return
    end

    -- 1. 清除：KEY_DOWNLOADED..resId
    UnityPlayerPrefs.SetInt(KEY_DOWNLOADED .. resId, STATE_DEFAULT)
    DownloadedDic[resId] = STATE_DEFAULT

    -- 2. 清除：KEY_LAUNCH_DOWNLOAD_RECORD..resId
    UnityPlayerPrefs.SetInt(KEY_LAUNCH_DOWNLOAD_RECORD .. resId, STATE_DEFAULT)
    LaunchDownloadRecord[resId] = STATE_DEFAULT

    UnityPlayerPrefs.Save()

    CsLog.Debug("[XLaunchDlcManager] ClearDownloadRecord 完成, resId = " .. tostring(resId))
end

M.SetLaunchDownloadRecord = function (id)
    local state = STATE_START
    LaunchDownloadRecord[id] = state
    UnityPlayerPrefs.SetInt(KEY_LAUNCH_DOWNLOAD_RECORD .. id, state)
    if M.OpenLog then CsLog.Debug("SetLaunchDownloadRecord:" .. tostring(id)) end
end

M.ClearLaunchDownloadRecord = function (id)
    local state = STATE_DEFAULT
    LaunchDownloadRecord[id] = state
    UnityPlayerPrefs.SetInt(KEY_LAUNCH_DOWNLOAD_RECORD .. id, state)
    if M.OpenLog then CsLog.Debug("ClearLaunchDownloadRecord:" .. tostring(id)) end
end

M.SetRemoveResIdsRecord = function (resIdList)
    -- print("SP/DN SetRemoveResIdsRecord",resIdList,resIdList and resIdList[1], debug.traceback())
    if type(resIdList) == "table" then
        resIdList = table.concat(resIdList, ",")
    else
        resIdList = ""
    end
    UnityPlayerPrefs.SetString(KEY_REMOVE_RESID_LIST, resIdList)
    M.ResIdsRecordDirty = true
end

M.GetRemoveResIdsRecord = function()
    if not M.ResIdsRecordDirty and M.ResIdDic then return M.ResIdDic or XLaunchConst.EmptyTable end
    M.ResIdsRecordDirty = false
    local resIdString = UnityPlayerPrefs.GetString(KEY_REMOVE_RESID_LIST)
    M.ResIdDic = {} -- key = resId, value = true
    if resIdString and resIdString ~= "" then
        for resIdStr in string.gmatch(resIdString, "[^,]+") do
            -- 过滤空字段
            if resIdStr ~= "" then
                local resId = tonumber(resIdStr)
                if resId then
                    M.ResIdDic[resId] = true
                end
            end
        end
    end
    return M.ResIdDic
end

M.IsSubPackageFinished = function(subPackageId)
    local key = KEY_SUBPACKAGE_FINISHED .. tostring(subPackageId)
    local val = UnityPlayerPrefs.GetInt(key, 0)
    return val == 1
end

M.SetSubPackageFinished = function(subPackageId, isFinished)
    local key = KEY_SUBPACKAGE_FINISHED .. tostring(subPackageId)
    local val = isFinished and 1 or 0
    UnityPlayerPrefs.SetInt(key, val)
    UnityPlayerPrefs.Save()
    CsLog.Debug("[XLaunchDlcManager] SetSubPackageFinished: " .. tostring(subPackageId) .. " -> " .. tostring(isFinished))
end

-- 检查分包是否处于激活状态（用户点过下载且没卸载）
M.IsSubPackageActive = function(subPackageId)
    if not subPackageId then return false end
    local key = KEY_SUBPACKAGE_ACTIVE .. tostring(subPackageId)
    local val = UnityPlayerPrefs.GetInt(key, 0)
    return val == 1
end

-- 设置分包激活状态
M.SetSubPackageActive = function(subPackageId, isActive)
    if not subPackageId then return end
    local key = KEY_SUBPACKAGE_ACTIVE .. tostring(subPackageId)
    local val = isActive and 1 or 0
    UnityPlayerPrefs.SetInt(key, val)
    UnityPlayerPrefs.Save()
    if M.OpenLog then CsLog.Debug("[XLaunchDlcManager] SetSubPackageActive: " .. tostring(subPackageId) .. " -> " .. tostring(isActive)) end
end

-- region 玩家下载选择与共享文件卸载保护
-- AddResToDownload 写1，记录玩家下载选择（含整包下载和续传）；暂停/完成保留，_UninstallResCore 实际卸载时改0。
-- 0表示当前未记录主动下载该Res，文件仍可能随其他Res下载齐；1使目标外、未卸载owner的共享文件受_IsFileProtected保护。
-- 当前流程不写2，也不按旧进度迁成2；只兼容读取已存2，由_IsFileProtected保护该owner的共享文件，
-- IsResUsedByOtherProcessSubpackage还会在有其他父包时保留该Res，不代表所有旧资源都受保护。
-- ResolveResIndex 完成后只为缺失键补0，保留已有1/2；不从旧下载缓存、文件进度或完成态推断玩家选择。
-- 此记录独立于启动热更选择键KEY_LAUNCH_DOWNLOAD_RECORD，也不表示物理文件下载进度。
M.SetResDownloadRequest = function(resId)
    UnityPlayerPrefs.SetInt(KEY_RES_DOWNLOAD_REQUEST .. tostring(resId), 1)
    UnityPlayerPrefs.Save()
end

M.HasResDownloadRequest = function(resId)
    return UnityPlayerPrefs.GetInt(KEY_RES_DOWNLOAD_REQUEST .. tostring(resId), 0) == 1
end

M.ClearResDownloadRequest = function(resId)
    UnityPlayerPrefs.SetInt(KEY_RES_DOWNLOAD_REQUEST .. tostring(resId), 0)
    UnityPlayerPrefs.Save()
end

M.HasLegacyResDownloadKeep = function(resId)
    return UnityPlayerPrefs.GetInt(KEY_RES_DOWNLOAD_REQUEST .. tostring(resId), 0) == 2
end

-- 只为缺失键补0；文件齐全可能来自共享下载，不能据此补玩家下载记录。
M.InitResDownloadRequests = function(resIds)
    local changed = false
    for resId in pairs(resIds) do
        local key = KEY_RES_DOWNLOAD_REQUEST .. tostring(resId)
        if UnityPlayerPrefs.GetInt(key, -1) == -1 then
            UnityPlayerPrefs.SetInt(key, 0)
            changed = true
        end
    end
    if changed then UnityPlayerPrefs.Save() end
end

-- endregion 玩家下载选择与共享文件卸载保护

-- 检查分包是否跳过热更自动补全
M.IsSubPackageSkipAutoComplete = function(subPackageId)
    if not subPackageId then return false end
    local key = KEY_SUBPACKAGE_SKIP_AUTO_COMPLETE .. tostring(subPackageId)
    return UnityPlayerPrefs.GetInt(key, 0) == 1
end

-- 设置分包跳过热更自动补全标记
M.SetSubPackageSkipAutoComplete = function(subPackageId, isSkip)
    if not subPackageId then return end
    local key = KEY_SUBPACKAGE_SKIP_AUTO_COMPLETE .. tostring(subPackageId)
    local val = isSkip and 1 or 0
    UnityPlayerPrefs.SetInt(key, val)
    UnityPlayerPrefs.Save()
    CsLog.Debug("[XLaunchDlcManager] SetSubPackageSkipAutoComplete: " .. tostring(subPackageId) .. " -> " .. tostring(isSkip))
end
--====启动逻辑接口 end=====


--======== 游戏业务层接口 begin ====

M.GetIndexInfo = function()
    return DlcIndexInfo
end

--是否选中wifi自动下载
M.IsSelectWifiAutoDownload = function()
    -- 默认不选中 1145286624001203932
    return UnityPlayerPrefs.GetInt(IS_SELECT_WIFI_AUTO_DOWNLOAD, STATE_DEFAULT) == STATE_START
end

M.SetSelectWifiAutoDownloadValue = function(isSelect)
    local value = isSelect and STATE_START or STATE_DEFAULT
    UnityPlayerPrefs.SetInt(IS_SELECT_WIFI_AUTO_DOWNLOAD, value)
end

M.IsSelectWifiAutoDownloadMainline = function()
    return UnityPlayerPrefs.GetInt(IS_SELECT_WIFI_AUTO_DOWNLOAD_MAINLINE, STATE_DEFAULT) == STATE_START
end

M.ClearSelectWifiAutoDownloadMainline = function()
    UnityPlayerPrefs.DeleteKey(IS_SELECT_WIFI_AUTO_DOWNLOAD_MAINLINE)
    UnityPlayerPrefs.Save()
end

M.SetLaunchWifiAutoDownloadSelection = function(downloadMainline, downloadNecessary)
    UnityPlayerPrefs.SetInt(IS_SELECT_WIFI_AUTO_DOWNLOAD_MAINLINE, downloadMainline and STATE_START or STATE_DEFAULT)
    M.SetSelectWifiAutoDownloadValue(downloadNecessary)
    UnityPlayerPrefs.Save()
end

M.CheckSubpackageChannel = function()
    local channels = CS.XRemoteConfig.SubPackAppChannel --字符串，直接判断是否包含对应Id
    if channels == nil or #channels == 0 then
        return true
    end
    local channelId = tostring(CS.XHeroSdkAgent.GetChannelId())
    if channels == nil or channels == "nil" or channels == "0" then
        return false
    end
    local channelList = XLaunchConst.Split(channels, ",")
    for _, channel in ipairs(channelList) do
        if string.find(channel, channelId) then
            return true
        end
    end
    return false
end

M.CheckSubpackageOpen = function()
    if CS.XResourceManager.NeedLaunchTest then
        return true
    end
    if CS.XUiPc.XUiPcManager.IsPcMode() then
        return false
    end

    --选择类型
    if CS.XRemoteConfig.LaunchSelectType == nil or CS.XRemoteConfig.LaunchSelectType == 0 then
        return false
    end

    --构建
    if not CS.XInfo.IsDlcBuild then
        return false
    end

    --提审模式
    if CS.XRemoteConfig.IsHideFunc then
        return false
    end
    
    return M.CheckSubpackageChannel()
end

--- 切割ResIds resId|resId|resId.... , 如果
---@return number[]
M.SplitResIds = function(value, isMap, cache, separator) 
    local resIds = cache or {}
    if value == nil or value == "" then
        return resIds
    end
    -- 兼容逗号和竖线分隔符
    local pattern = separator and ("[^" .. separator .. "]+") or "[^,|]+"
    for numStr in string.gmatch(tostring(value), pattern) do
        if numStr ~= "" then
            local num = tonumber(numStr)
            if num then
                if isMap then
                    resIds[num] = true
                else
                    resIds[#resIds + 1] = num
                end
            else
                error("无效数字格式: " .. numStr .. ", value: " .. tostring(value))
            end
        end
    end
    return resIds
end

M.CheckResIsIgnoreDownload = function(resId, needShowSelect, isOpen)
    --分包不开启，则不忽略
    if not isOpen then
        return false
    end
    --如果展示选择框，则不忽略，在玩家选择完之后剔除
    if needShowSelect then
        return false
    end
    --如果已经下载，则不忽略
    if XLaunchDlcManager.CheckNeedDownload(resId, needShowSelect) then
        return false
    end
    if not DlcIgnoreDownloadIfNotDownload then
        DlcIgnoreDownloadIfNotDownload = {}
        local keyStr = CS.XLaunchManager.LaunchConfig:GetString("LaunchIgnoreSelectResKey")
        local storage = CS.XLaunchManager.LaunchRemoveSelectSubPackageIds
        --为空则不忽略
        if storage == nil then
            return false
        end

        local subPackageMap = {}
        local subPackageStorage = CS.XLaunchManager.SubPackageTab
        if subPackageStorage then
            local spPairs = subPackageStorage.keyValuePairs
            for i = 0, spPairs.Length - 1 do
                local kv = spPairs[i]
                subPackageMap[kv.Key] = kv.Value
            end
        end

        if keyStr and keyStr ~= "" then
            local split = keyStr .. "|"
            local map = {}
            for key in string.gmatch(split, "([^|]*)|") do
                if key ~= "" then
                    map[key] = true
                end
            end
            for i = 0, storage.keyValuePairs.Length - 1 do
                local kv = storage.keyValuePairs[i]
                local k = kv.Key
                if map[k] then
                    for subId in string.gmatch(tostring(kv.Value), "[^,|]+") do
                        local resIdsStr = subPackageMap[subId]
                        if resIdsStr then
                            XLaunchDlcManager.SplitResIds(resIdsStr, true, DlcIgnoreDownloadIfNotDownload)
                        end
                    end
                end
            end
        end
    end
    --存在则不忽略
    return DlcIgnoreDownloadIfNotDownload[resId] ~= nil
end

--====AutoDownload涂装资源 begin=====
local AutoDownloadResIds = nil

--- 清理在热更阶段产生的local变量
M.ClearLaunchCache = function()
    DlcIgnoreDownloadIfNotDownload = nil
    AutoDownloadResIds = nil
end

--- 初始化自动下载Res集合，涂装和章节共用后续下载判断。
M.InitAutoDownloadResIds = function()
    if AutoDownloadResIds then
        return
    end
    AutoDownloadResIds = {}
    for _, configKey in ipairs({ "AutoDownloadFashionResIds", "AutoDownloadChapterResIds" }) do
        local _, resIdsStr = CS.XLaunchManager.LaunchConfig:TryGetString(configKey, false)
        if resIdsStr and resIdsStr ~= "" and resIdsStr ~= "null" then
            local count = 0
            for resId in string.gmatch(resIdsStr, "([^,]+)") do
                local id = tonumber(resId)
                if id then
                    AutoDownloadResIds[id] = true
                    count = count + 1
                end
            end
            CsLog.Debug("[DLC] " .. configKey .. " loaded, count: " .. count)
        else
            CsLog.Debug("[DLC] " .. configKey .. ": empty or not found")
        end
    end
end

--- 检查ResId是否为自动下载资源
---@param resId number
---@return boolean
M.IsAutoDownloadRes = function(resId)
    if not AutoDownloadResIds then
        M.InitAutoDownloadResIds()
    end
    return AutoDownloadResIds[resId] == true
end
--====AutoDownload资源 end=====

--====Sub级auto-complete冲突检测 begin=====
--- 检查某个 SubPackage 下是否有任何 ResId 存在 RES级卸载意图
--- 用于 Launch 阶段 auto-complete 前的冲突检测：
--- 当 Sub 下有任何 Res 被用户在游戏内执行过 RES级卸载，
--- 说明用户已进行过精细管理，不应再整体自动补全该 Sub
---@param subPackageId number
---@return boolean
M.HasAnyUninstalledResInSub = function(subPackageId)
    if not subPackageId then return false end

    -- 先检查是否有卸载记录
    local str = UnityPlayerPrefs.GetString(KEY_UNINSTALLED_RESID_LIST, "")
    if str == "" then return false end

    -- 解析卸载列表为 set
    local uninstalledSet = {}
    for idStr in string.gmatch(str, "[^,]+") do
        local id = tonumber(idStr)
        if id then
            uninstalledSet[id] = true
        end
    end

    -- 通过 SubPackageTab 获取该 Sub 的所有 ResId
    local subPackageStorage = CS.XLaunchManager.SubPackageTab
    if not subPackageStorage then return false end

    local resIdsStr = nil
    local spPairs = subPackageStorage.keyValuePairs
    for i = 0, spPairs.Length - 1 do
        local kv = spPairs[i]
        if kv.Key == subPackageId then
            resIdsStr = tostring(kv.Value)
            break
        end
    end

    if not resIdsStr or resIdsStr == "" then return false end

    -- 检查该 Sub 下是否有任何 res 在卸载列表中
    for resId in string.gmatch(resIdsStr, "[^,]+") do
        local id = tonumber(resId)
        if id and uninstalledSet[id] then
            return true
        end
    end

    return false
end
--====Sub级auto-complete冲突检测 end=====

--======== 业务层接口 end ====

-- region 热更新逻辑

-- 初始化资源ID与子资源ID的映射表
M.InitResIdToSubIdMap = function()
    if ResId2SubIdMap then return end
    ResId2SubIdMap = {}
    SubIdMap = {}
    local needReload = false
    local subPackageStorage = CS.XLaunchManager.SubPackageTab
    if subPackageStorage then
        local spPairs = subPackageStorage.keyValuePairs
        for i = 0, spPairs.Length - 1 do
            local kv = spPairs[i]
            local subId = kv.Key
            local resIdsStr = kv.Value
            for resId in string.gmatch(tostring(resIdsStr), "[^,]+") do
                ResId2SubIdMap[tonumber(resId)] = subId
            end
            SubIdMap[subId] = true
            if not M.IsSubPackageSkipAutoComplete(subId) then
                needReload = true
            end
        end
    end
end

local ResIdSizeDic = nil
local FileName2ResId = {} -- fileName -> {resId...}，最后一个为原先后写覆盖的归属
local FileName2ResIdList = nil -- fileName -> resId或{resId...}(多归属才建表) 显示端精确计算用
local FileName2HasNecessary = nil -- fileName -> true 文件被必须进包/初始包resId引用，恒下载不可省
local FileRemovableSize = nil -- fileName -> size 显示端"可剔除"文件大小表(在下载表、非base)
local ResId2RemovableFiles = nil -- resId -> {fileName...} 反向索引(可剔除且非必须进包文件)，点击增量计算用
local XFileInfoFlagIndex = XLaunchConst.XFileInfoFlagIndex
local XFileInfoVersionIndex =  XLaunchConst.XFileInfoVersionIndex
local XFileInfoSha1Index = XLaunchConst.XFileInfoSha1Index
local XFileInfoSizeIndex = XLaunchConst.XFileInfoSizeIndex

-- 获取ResId大小表，key为ResId，value为ResId对应的大小资源大
M.GetResSizeDic = function()
    return ResIdSizeDic or XLaunchConst.EmptyTable
end

-- 释放选择界面显示端临时数据(确认选择后UI不再需要计算)
M.ClearSelectSizeCache = function()
    FileName2ResIdList = nil
    FileName2HasNecessary = nil
    FileRemovableSize = nil
    ResIdSizeDic = nil
    ResId2RemovableFiles = nil
    SubIdMap = nil
    M.ResIdDic = nil
end

-- 是DLC分包资源
M.IsDlcAsset = function(fileName)
    return FileName2ResId[fileName] ~= nil
end

local function AddFileOwner(fileName, resId)
    local owners = FileName2ResId[fileName]
    if not owners then
        FileName2ResId[fileName] = { resId }
        return true
    end
    for _, ownerResId in ipairs(owners) do
        if ownerResId == resId then
            return false
        end
    end
    owners[#owners + 1] = resId
    return true
end

-- 新式索引在InitResTable内建完；旧式SetDlcIndexInfo路径首次访问时补建。
---@return table<string, number[]>
M.GetFileToResIds = function()
    return FileName2ResId
end

-- 区分包内
M.IsOutPackage = function(infoData, packageInfo)
    if packageInfo then
        local packageFlag = packageInfo[XFileInfoFlagIndex]
        if packageFlag == 0 then
            local packageSha1 = packageInfo[XFileInfoSha1Index]
            local newSha1 = infoData[XFileInfoSha1Index]
            if packageSha1 == newSha1 then
                return false
            end
        end
    end
    return true
end

-- 初始化资源表
M.InitResTable = function(resMap, tableMap, baseABList, firstPackageResIdList, packageIndexTable)
    if IsInit then
        return
    end
    IsInit = true

    -- 首包必须ResId
    M.SetFirstPackageResIds(firstPackageResIdList)

    -- 仅初始化期间按文件名复用 info；DlcIndexInfo 各 Res 只保留连续数组。
    local sharedInfoByFileName = {}
    for resId, fileNameMap in pairs(resMap) do
        local isNecessary = M.IsFirstPackageResId(resId)
        if not isNecessary then
            local infoList = {}
            for _, fileName in pairs(fileNameMap) do
                if not baseABList[fileName] then
                    local infoData = tableMap[fileName]
                    if infoData and M.IsOutPackage(infoData, packageIndexTable[fileName])
                        and AddFileOwner(fileName, resId) then
                        local dlcInfo = sharedInfoByFileName[fileName]
                        if not dlcInfo then
                            -- 游戏内分包只读取文件名、SHA1、大小和版本
                            dlcInfo = {
                                fileName,
                                infoData[XFileInfoSha1Index],
                                infoData[XFileInfoSizeIndex],
                                infoData[XFileInfoVersionIndex],
                            }
                            sharedInfoByFileName[fileName] = dlcInfo
                        end
                        infoList[#infoList + 1] = dlcInfo
                    end
                end
            end
            DlcIndexInfo[resId] = infoList
            
            local value = UnityPlayerPrefs.GetInt(KEY_LAUNCH_DOWNLOAD_RECORD .. resId, STATE_DEFAULT)
            LaunchDownloadRecord[resId] = value
            if IsRecordAllDlcId and value == STATE_DEFAULT then
                IsRecordAllDlcId = false
            end
            
            local downloadState = UnityPlayerPrefs.GetInt(KEY_DOWNLOADED .. resId, STATE_DEFAULT)
            DownloadedDic[resId] = downloadState
        end
    end

    M.InitResIdToSubIdMap()
    CsLog.Debug("[DLC] dlc is all record = " .. tostring(IsRecordAllDlcId))
end

-- 初始化包res id
M.IsFirstPackageResId = function(resId)
    if not M._FirstPackageResIdsMap then return false end
    return M._FirstPackageResIdsMap[resId]-- == true
end

-- 设置初始包res id
M.SetFirstPackageResIds = function(resIds)
    if not resIds or M._FirstPackageResIdsMap then return end
    M._FirstPackageResIdsMap = {}
    for _, resId in pairs(resIds) do
        M._FirstPackageResIdsMap[resId] = true
    end
end

-- 计算各resId剔除分包时实际可省下的下载大小
-- 口径与ListDlc实际剔除保持一致：基础包(base表)文件不会被剔除、必须进包resId整体不会被剔除
M.CalculateDownloadSize = function(resMap, needAbMap, needPatchMap, baseTable)
    local XFileInfoSizeIndex = XLaunchConst.XFileInfoSizeIndex
    -- 清空历史残留：模块级表，同进程多次流程会残留旧数据
    ResIdSizeDic = {}
    FileName2ResIdList = {}
    FileName2HasNecessary = {}
    FileRemovableSize = {}
    ResId2RemovableFiles = nil
    local repeatMap = {}
    for resId, fileNameMap in pairs(resMap) do
        ResIdSizeDic[resId] = 0
        -- NeedDownloadByResId对必须进包resId(自动下载涂装/初始包)直接返回true，勾掉也仍会下载，不参与剔除统计。
        -- 但仍要遍历其文件并占用repeatMap：InitDlcAsset按first-wins给共享文件标needDownload，
        -- 两处遍历同一张表(pairs顺序一致)，必须同样预占，否则共享文件会被后续resId重复计入显示端
        local isNecessaryRes = M.IsBaseAssetByResId(resId)
        for _, fileName in pairs(fileNameMap) do
            -- 构建文件归属映射：单值直接存resId，出现多归属才升级为列表，节省大量小表
            local exist = FileName2ResIdList[fileName]
            if exist == nil then
                FileName2ResIdList[fileName] = resId
            elseif type(exist) == "table" then
                exist[#exist + 1] = resId
            else
                FileName2ResIdList[fileName] = { exist, resId }
            end
            if isNecessaryRes then
                FileName2HasNecessary[fileName] = true
            end

            if not repeatMap[fileName] then
                local patchInfo = needPatchMap[fileName]
                local abInfo = needAbMap[fileName]
                if patchInfo or abInfo then
                    if isNecessaryRes then
                        -- 必须进包resId的文件恒下载，不参与剔除统计(占位)
                    elseif baseTable[fileName] then
                        -- 基础包文件ListDlc不会剔除，不参与剔除统计(占位)
                    else
                        -- 只统计确实进入当前Res索引的文件。
                        local owners = FileName2ResId[fileName]
                        local isInRes = false
                        if owners then
                            for _, ownerResId in ipairs(owners) do
                                if ownerResId == resId then
                                    isInRes = true
                                    break
                                end
                            end
                        end
                        if isInRes then
                            local size = patchInfo and patchInfo.Size or abInfo[XFileInfoSizeIndex]
                            ResIdSizeDic[resId] = ResIdSizeDic[resId] + size
                            -- 文件级可剔除大小表：显示端精确计算用
                            FileRemovableSize[fileName] = size
                        end
                    end
                    repeatMap[fileName] = true
                end
            end
        end
    end
end

-- 按勾选结果精确计算显示端剔除大小(与实际端InitDlcAsset的true优先/OR语义一致)：
-- 文件仅当其所有归属resId都在removedSet中(且不被必须进包resId引用、非base)时，勾掉后实际才不会下载
---@param removedSet table<number, boolean> 被勾掉剔除的resId集合
---@return number
M.CalculateRemoveSize = function(removedSet)
    local size = 0
    for fileName, fileSize in pairs(FileRemovableSize) do
        if not FileName2HasNecessary[fileName] then
            local resIds = FileName2ResIdList[fileName]
            if resIds ~= nil then
                local allRemoved = true
                if type(resIds) == "table" then
                    for i = 1, #resIds do
                        if not removedSet[resIds[i]] then
                            allRemoved = false
                            break
                        end
                    end
                else
                    allRemoved = removedSet[resIds] == true
                end
                if allRemoved then
                    size = size + fileSize
                end
            end
        end
    end
    return size
end

-- 构建反向索引：resId -> 其归属的可剔除文件列表(排除必须进包/基础包文件)。
-- 索引只依赖CalculateDownloadSize产出的静态文件表，构建一次后复用；
-- 点击翻转勾选时仅重算翻转resId涉及的文件，避免每次全量扫描FileRemovableSize
M.EnsureResIdFileIndex = function()
    if ResId2RemovableFiles ~= nil then
        return
    end
    ResId2RemovableFiles = {}
    for fileName in pairs(FileRemovableSize) do
        if not FileName2HasNecessary[fileName] then
            local resIds = FileName2ResIdList[fileName]
            if resIds ~= nil then
                if type(resIds) == "table" then
                    for i = 1, #resIds do
                        local list = ResId2RemovableFiles[resIds[i]]
                        if list == nil then
                            list = {}
                            ResId2RemovableFiles[resIds[i]] = list
                        end
                        list[#list + 1] = fileName
                    end
                else
                    local list = ResId2RemovableFiles[resIds]
                    if list == nil then
                        list = {}
                        ResId2RemovableFiles[resIds] = list
                    end
                    list[#list + 1] = fileName
                end
            end
        end
    end
end

-- 增量计算勾选变化引起的剔除大小变化：仅遍历toggledResIds归属的文件，
-- 对比其在old/new两个勾掉集合下"所有归属resId是否都被勾掉"的差异累加/扣减。
-- 口径与CalculateRemoveSize完全一致，仅是遍历范围从全部文件缩小为受影响文件
---@param toggledResIds table<number, boolean> 本次翻转的resId集合
---@param oldRemovedSet table<number, boolean> 翻转前的勾掉resId集合
---@param newRemovedSet table<number, boolean> 翻转后的勾掉resId集合
---@return number 剔除大小增量(新-旧)
M.CalculateRemoveSizeDelta = function(toggledResIds, oldRemovedSet, newRemovedSet)
    M.EnsureResIdFileIndex()
    local delta = 0
    local visited = {} -- 文件可能归属多个翻转resId，去重避免重复计算
    for resId in pairs(toggledResIds) do
        local files = ResId2RemovableFiles[resId]
        if files ~= nil then
            for i = 1, #files do
                local fileName = files[i]
                if not visited[fileName] then
                    visited[fileName] = true
                    local owners = FileName2ResIdList[fileName]
                    local oldAll = true
                    local newAll = true
                    if type(owners) == "table" then
                        for j = 1, #owners do
                            local owner = owners[j]
                            if not oldRemovedSet[owner] then oldAll = false end
                            if not newRemovedSet[owner] then newAll = false end
                        end
                    else
                        if not oldRemovedSet[owners] then oldAll = false end
                        if not newRemovedSet[owners] then newAll = false end
                    end
                    if oldAll ~= newAll then
                        local size = FileRemovableSize[fileName]
                        if newAll then
                            delta = delta + size
                        else
                            delta = delta - size
                        end
                    end
                end
            end
        end
    end
    return delta
end

-- resId是否必须进包的dlc资源
M.IsBaseAssetByResId = function(resId)
    -- 不卸载资源的情况，自动下载的资源必须下载
    if M.IsAutoDownloadRes(resId) then
        return true
    end
    if M.IsFirstPackageResId(resId) then
        return true
    end
    return false
end

-- resId是否需要下载
---@param resId number
---@param removeResIdsRecord table<number, boolean>|nil 勾掉剔除集合；nil时读持久化记录(预演基础模式时传空表)
M.NeedDownloadByResId = function(resId, removeResIdsRecord)
    -- 关闭分包功能就是全部需要下载
    if not M.CheckSubpackageOpen() then
        return true
    end

    -- 如果卸载了就不用下载
    if M.HasUninstalledResId(resId) then
        return false
    end

    -- 是不是必须进包的dlc资源
    if M.IsBaseAssetByResId(resId) then
        return true
    end

    local downloadMark = M.CheckNeedDownload(resId)
    -- 在选择的移除列表中的资源不用下载(最初的选择列表)
    if removeResIdsRecord == nil then
        removeResIdsRecord = M.GetRemoveResIdsRecord()
    end
    if not downloadMark and removeResIdsRecord[resId] then
        return false
    end

    -- 在忽略列表中的资源不用下载
    if M.CheckResIsIgnoreDownload(resId) then
        return false
    end

    -- 以上列表都没有命中，查看是不是下载缓存的需要下载
    if downloadMark then
        return true
    end

    -- 是子模块资源包需要下载
    local parentSubId = ResId2SubIdMap and ResId2SubIdMap[resId]
    if parentSubId and M.IsSubPackageActive(parentSubId) then
        return true
    end

    -- 其余情况不能下载
    return false
end

M.WriteDownloadAllCache = function ()
    for _, infoList in pairs(DlcIndexInfo) do
        for _, info in pairs(infoList) do
            DownloadedMap[info[1]] = true
        end
    end
end

-- 写入下载缓存
---@param finishName string 下载完成的文件名
M.WriteDownloadCache = function(finishName, downloaded, isFileName, skipCheckExt)
    if not M.CheckSubpackageOpen() then
        return
    end
    local fileName
    if isFileName then
        fileName = finishName
    else
        fileName = XLaunchConst.GetFileName(finishName)
    end
    if not skipCheckExt then
        -- .patch结尾的文件不记录下载缓存
        if stringSub(fileName, -6) == ".patch" then
            return
        end
    end
    if not M.IsDlcAsset(fileName) then
        return
    end
    DownloadedMap[fileName] = downloaded
end

-- endregion 热更新逻辑

return XLaunchDlcManager
