----------------------------------------------------------------------------------------------------
-- XModuleUpdateStateShowSelectDownload.lua
-- description: 模块更新 - 选择下载界面
-- Created by liang qian
-- --------------------------------------------------------------------------------------------------

local CsInfo = CS.XInfo
local CsGameEventManager = CS.XGameEventManager.Instance

local XModuleUpdateStateBase = require("XLaunchUpdate/XModuleUpdateState/XModuleUpdateStateBase")

---@class XModuleUpdateStateShowSelectDownload : XModuleUpdateStateBase
local XModuleUpdateStateShowSelectDownload = XLaunchConst.CreateMetaTable("XModuleUpdateStateShowSelectDownload", XModuleUpdateStateBase)

-- (热更新下载不会读取resid是否需要下载)
---@override XModuleUpdateStateBase.OnEnter
function XModuleUpdateStateShowSelectDownload:OnEnter()
    self.XLaunchDlcManager = require("XLaunchDlcManager")
    if not self.XLaunchDlcManager.NeedShowSelect() then
        self:OnFinish()
        return
    end

    local dlcIndexTable = self.UpdateManager.NewVersionDlcIndexTable
    if not dlcIndexTable or not next(dlcIndexTable) then
        CS.XLog.Warning("[XModuleUpdateStateShowSelectDownload] no dlc index table")
        self:OnFinish()
        return
    end

    local downloadAbMap = self.UpdateManager:GetDownloadABMap() or XLaunchConst.EmptyTable
    local downloadPatchMap = self.UpdateManager:GetDownloadPatchMap() or XLaunchConst.EmptyTable
    local baseMap = self.UpdateManager:GetUpdateCheckTable() or XLaunchConst.EmptyTable

    -- 全量包大小（base + index dlc table）
    local allUpdateSize = self.UpdateManager:GetTotalDownloadSize()
    if allUpdateSize <= 0 then
        self:OnFinish()
        return
    end

    -- 传入基础包表(base表)：ListDlc不会剔除基础包文件，统计剔除大小需跳过，保持两端口径一致
    self.XLaunchDlcManager.CalculateDownloadSize(
        dlcIndexTable, 
        downloadAbMap, 
        downloadPatchMap, 
        baseMap)
    -- 清空下载标记后再预演基础模式：实际确认基础包时LaunchDownloadRecord同样是全默认
    self.XLaunchDlcManager.ClearAllLaunchDownloadRecord()
    self.XLaunchDlcManager.ClearAllSubIdMapRecord()

    -- 基础包实际下载大小：预演基础模式(全部可剔除分包未勾选)下InitDlcAsset(OR语义)+ListDlc剔除后的
    -- 实际剩余下载量，与确认后DownloadStartTips的GetTotalDownloadSize口径一致。
    local updateSize = self:_CalcBasicActualDownloadSize(dlcIndexTable, downloadAbMap, downloadPatchMap)

    local notifyEventFunc
    notifyEventFunc = function(evt, data)
        CsGameEventManager:RemoveEvent(CS.XEventId.EVENT_LAUNCH_DONE_DOWNLOAD_SELECT, notifyEventFunc)
        local isFullDownload, removeResIds, removeSubIdMap
        if data.Length > 0 then
            isFullDownload = data[0]
        end
        if data.Length > 1 then
            removeResIds = data[1] or {}
        end
        if data.Length > 2 then
            removeSubIdMap = data[2] or {}
        end
        self:OnDoneSelect(isFullDownload, removeResIds, removeSubIdMap)
    end
    CsGameEventManager:RegisterEvent(CS.XEventId.EVENT_LAUNCH_DONE_DOWNLOAD_SELECT, notifyEventFunc)
    CsGameEventManager:Notify(CS.XEventId.EVENT_LAUNCH_SHOW_DOWNLOAD_SELECT, updateSize, allUpdateSize)
end

function XModuleUpdateStateShowSelectDownload:OnDoneSelect(isFullDownload, removeResIds, removeSubIdMap)
    -- print("SP/DN OnDoneSelect", isFullDownload, UpdateTableCount, removeResIds, type(removeResIds) == "table" and table.unpack(removeResIds))
    self.XLaunchDlcManager.DoneSelect(CsInfo.Version)
    self.XLaunchDlcManager.SetIsFullDownload(isFullDownload)
    local hasRemoveResIds = removeResIds and type(removeResIds) == "table" and next(removeResIds)
    -- 防止版本更新时切换与上一次下载选项不同的情况错误读取到removeResIds
    self.XLaunchDlcManager.SetRemoveResIdsRecord(hasRemoveResIds and removeResIds or "")
    if isFullDownload then
        -- 设置subid
        self.XLaunchDlcManager.SetRemoveSubIdMapRecord(removeSubIdMap)
        self.XLaunchDlcManager.SetAllLaunchDownloadRecord()
    end
    -- 选择已确认，释放显示端临时数据(文件归属映射/可剔除大小表等)，降低内存占用
    self.XLaunchDlcManager.ClearSelectSizeCache()

    self:OnFinish()
end

-- 预演基础模式的实际下载大小，与InitDlcAsset/ListDlc同一口径：
-- 1) 按dlcIndexTable给文件标needDownload，true优先(与InitDlcAsset的OR语义一致)
-- 2) ListDlc仅剔除 needDownload==false 且不在base表内的文件
-- 基础模式确认后removeResIdsRecord会被清空(下基础包不记录剔除数据)，预演时传空表模拟
---@param dlcIndexTable table
---@param downloadAbMap table
---@param downloadPatchMap table
---@return number
function XModuleUpdateStateShowSelectDownload:_CalcBasicActualDownloadSize(dlcIndexTable, downloadAbMap, downloadPatchMap)
    local needFlags = {}
    for resId, resTable in pairs(dlcIndexTable) do
        local needDownload = self.XLaunchDlcManager.NeedDownloadByResId(resId, XLaunchConst.EmptyTable)
        for _, fileName in pairs(resTable) do
            if not needFlags[fileName] then
                needFlags[fileName] = needDownload
            end
        end
    end

    local size = 0
    -- 复用 DownloadPatchInfo 生成的待下载队列，已缓存的 Patch 不计入下载量。
    for fileName, patchInfo in pairs(downloadPatchMap) do
        if needFlags[fileName] ~= false or self.UpdateManager:IsBaseRelative(fileName) then
            size = size + patchInfo.Size
        end
    end

    local XFileInfoSizeIndex = XLaunchConst.XFileInfoSizeIndex
    for fileName, info in pairs(downloadAbMap) do
        if not downloadPatchMap[fileName] and (needFlags[fileName] ~= false or self.UpdateManager:IsBaseRelative(fileName)) then
            size = size + info[XFileInfoSizeIndex]
        end
    end
    return size
end

return XModuleUpdateStateShowSelectDownload
