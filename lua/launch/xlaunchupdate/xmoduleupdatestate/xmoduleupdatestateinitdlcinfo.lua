----------------------------------------------------------------------------------------------------
-- XModuleUpdateStateInitDlcInfo.lua
-- description: 模块更新 - 初始化分包信息
-- Created by liang qian
-- --------------------------------------------------------------------------------------------------

local XModuleUpdateStateBase = require("XLaunchUpdate/XModuleUpdateState/XModuleUpdateStateBase")

---@class XModuleUpdateStateInitDlcInfo : XModuleUpdateStateBase
local XModuleUpdateStateInitDlcInfo = XLaunchConst.CreateMetaTable("XModuleUpdateStateInitDlcInfo", XModuleUpdateStateBase)

---@override XModuleUpdateStateBase.OnEnter
function XModuleUpdateStateInitDlcInfo:OnEnter()
    local XLaunchDlcManager = require("XLaunchDlcManager")
    local dlcIndexTable = self.UpdateManager.NewVersionDlcIndexTable
    if dlcIndexTable and next(dlcIndexTable) then
        -- 初始化
        XLaunchDlcManager.InitResTable(dlcIndexTable, 
            self.UpdateManager:GetFileInfos(), 
            self.UpdateManager.BaseABList or XLaunchConst.EmptyTable, 
            self.UpdateManager.FirstPackageResIdList or XLaunchConst.EmptyTable,
            self.UpdateManager.PackageIndexTable or XLaunchConst.EmptyTable)
    end

    XLaunchDlcManager.MigrateCoverInstallStoryLaunchRecord()

    local localCacheMap = {}
    local docPath = self.ModuleUpdateInfo:GetDocumentFilePathWithResType()
    local localFileList = CS.XFileTool.GetFileNames(docPath)
    for i = 0, localFileList.Count - 1 do
        local fileName = localFileList[i]
        if XLaunchDlcManager.IsDlcAsset(fileName) then
            XLaunchDlcManager.WriteDownloadCache(fileName, true, true, true)
        end
        localCacheMap[fileName] = true
    end
    localCacheMap["index"] = nil
    self.UpdateManager.LocalCacheMap = localCacheMap

    -- -- 读取已下载的缓存
    -- local downloadedCache = self.UpdateManager:GetDownloadedCache()
    -- for fileName, _ in pairs(downloadedCache) do
    --     XLaunchDlcManager.WriteDownloadCache(fileName, true, true)
    -- end

    self:OnFinish()
end

return XModuleUpdateStateInitDlcInfo
