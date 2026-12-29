----------------------------------------------------------------------------------------------------
-- XModuleUpdateStateDownloadAb.lua
-- description: 模块更新 - 下载Ab文件
-- Created by liang qian
-- --------------------------------------------------------------------------------------------------

local PlayerPrefs = CS.Haru.Sqlite.Storage.PlayerPrefs
local CsInfo = CS.XInfo

local XModuleUpdateStateBase = require("XLaunchUpdate/XModuleUpdateState/XModuleUpdateStateBase")

---@class XModuleUpdateStateDownloadAb : XModuleUpdateStateBase
local XModuleUpdateStateDownloadAb = XLaunchConst.CreateMetaTable("XModuleUpdateStateDownloadAb", XModuleUpdateStateBase)

function XModuleUpdateStateDownloadAb:Init()
    self._FinishCallback = function()
        self.UpdateManager:ClearDownloadABMap()
        
        if self.ModuleUpdateInfo:IsMatrixUpdate() then
            -- 统计
            local cost_time = XLaunchConst.GetRunTime() - (self.START_TIME or 0)
            local speed = cost_time > 0 and self._updateSize / cost_time or 0
            -- 1:基础资源 2:完整资源
            local XLaunchDlcManager = require("XLaunchDlcManager")
            local downloadMode = XLaunchDlcManager.IsFullDownload() and 2 or 1
            local installedBuildNumber = PlayerPrefs.GetString(XLaunchConst.BuildNumberKey, "")
            local isFirstInstall = installedBuildNumber == ""
            local isMajorVersionUpdate = isFirstInstall or installedBuildNumber ~= CsInfo.BuildNumber
            local totalSize = self.ModuleUpdateInfo:GetRecordTotalDownloadSize(self._updateSize)
            local dict = {
                ["type"] = self.ModuleUpdateInfo.ResFileType,
                ["version"] = self.ModuleUpdateInfo:GetNewVersion(),
                ["size"] = self._updateSize,
                ["mode"] = downloadMode,
                ["cost"] = cost_time,
                ["speed"] = speed,
                ["isfirst"] = isFirstInstall and 1 or 0,
                ["ispatch"] = isMajorVersionUpdate and 1 or 0,
                ["extra"] = XLaunchDlcManager.GetInitialDownloadExtra(),
                ["totalsize"] = totalSize,
                ["iscloud"] = CS.XInfo.IsCloudGame and 1 or 0,
            }
            dict["app_channel_id"] = CS.XHeroSdkAgent.GetAppChannelId()
            dict["cdn"] = CS.XUriPrefix.PrimaryCdn[0]
            self.UpdateManager:DoRecord(dict, "80012", "DownloadNewFilesEnd")
            CS.XHeroSdkAgent.ApplogEvent("Resource_Download_End","")
        end
        self.UpdateManager:ResetSetProgressPart()
        self:OnFinish()
    end
end

function XModuleUpdateStateDownloadAb:IsEnter()
    return self.ModuleUpdateInfo:HasUpdated()
end

---@override XModuleUpdateStateBase.OnEnter
function XModuleUpdateStateDownloadAb:OnEnter()
    -- local isFix = self.UpdateManager:IsRepairFix()
    local map = self.UpdateManager:GetDownloadABMap()
    if not map or next(map) == nil then
        self:OnFinish()
        return
    end

    if self.ModuleUpdateInfo:IsMatrixUpdate() then
        self._updateSize = self.UpdateManager:GetTotalDownloadSize()
        -- 1:基础资源 2:完整资源
        local XLaunchDlcManager = require("XLaunchDlcManager")
        local downloadMode = XLaunchDlcManager.IsFullDownload() and 2 or 1
        local installedBuildNumber = PlayerPrefs.GetString(XLaunchConst.BuildNumberKey, "")
        local isFirstInstall = installedBuildNumber == ""
        local isMajorVersionUpdate = isFirstInstall or installedBuildNumber ~= CsInfo.BuildNumber
        local totalSize = self.ModuleUpdateInfo:GetRecordTotalDownloadSize(self._updateSize)
        local dict = {
            ["type"] = self.ModuleUpdateInfo.ResFileType,
            ["version"] = self.ModuleUpdateInfo:GetNewVersion(),
            ["size"] = self._updateSize,
            ["mode"] = downloadMode,
            ["isfirst"] = isFirstInstall and 1 or 0,
            ["ispatch"] = isMajorVersionUpdate and 1 or 0,
            ["extra"] = XLaunchDlcManager.GetInitialDownloadExtra(),
            ["totalsize"] = totalSize,
            ["iscloud"] = CS.XInfo.IsCloudGame and 1 or 0,
        }
        dict["app_channel_id"] = CS.XHeroSdkAgent.GetAppChannelId()
        dict["cdn"] = CS.XUriPrefix.PrimaryCdn[0]
        self.UpdateManager:DoRecord(dict, "80011", "StartDownloadNewFiles")

        self.START_TIME = XLaunchConst.GetRunTime()
    end
    local progressPart = self.UpdateManager:GetProgressPart()
    self.UpdateManager:DownloadABFiles(
        map,
        self._FinishCallback, nil,
        function(progress)
            local prog = self.UpdateManager:GetDownloadABProgress(progress)
            self.UpdateManager:UpdateProgress(prog)
        end, progressPart)
end

return XModuleUpdateStateDownloadAb
