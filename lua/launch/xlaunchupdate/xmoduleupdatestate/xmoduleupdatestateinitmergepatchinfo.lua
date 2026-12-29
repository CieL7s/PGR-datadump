----------------------------------------------------------------------------------------------------
-- XModuleUpdateStateInitMergePatchInfo.lua
-- description: 模块更新版本检查状态
-- Created by liang qian
-- --------------------------------------------------------------------------------------------------

require("XLaunchCommon/XMessagePack")

local CsFile = CS.System.IO.File
local CsLog = CS.XLog
local PCall = pcall
local ToString = tostring
local XModuleUpdateStateBase = require("XLaunchUpdate/XModuleUpdateState/XModuleUpdateStateBase")

---@class XModuleUpdateStateInitMergePatchInfo : XModuleUpdateStateBase
local XModuleUpdateStateInitMergePatchInfo = XLaunchConst.CreateMetaTable("XModuleUpdateStateInitMergePatchInfo", XModuleUpdateStateBase)

function XModuleUpdateStateInitMergePatchInfo:Init()
    self._tryMaxCount = 2
    self._infoPath = self.ModuleUpdateInfo:GetMergePatchInfoPath()
    self._StartTime = XLaunchConst.GetRunTime()
    self._MaxVersionOrder = self.ModuleUpdateInfo.MaxVersionOrder
    self._CurrentVersionOrder = self.ModuleUpdateInfo:GetSvnVersionIndex(self.ModuleUpdateInfo:GetOldVersion())
    self._NeedCheck = self._CurrentVersionOrder and self._MaxVersionOrder ~= self._CurrentVersionOrder
    self._IsMergePatchVersion = self._NeedCheck and self._MaxVersionOrder - self._CurrentVersionOrder < 40
end

function XModuleUpdateStateInitMergePatchInfo:IsEnter()
    return self.ModuleUpdateInfo:HasUpdated()
end

---@override XModuleUpdateStateBase.OnEnter
function XModuleUpdateStateInitMergePatchInfo:OnEnter()
    if CsFile.Exists(self._infoPath) then
        self:LoadMergePatchInfo()
    else
        XLaunchConst.RecordFileMark("merge_patch_info", 1, self.ModuleUpdateInfo:GetIndexSize(), 0, 0)
        local uriPrefixStr = self.ModuleUpdateInfo:GetMergePatchInfoUrl(not self._IsMergePatchVersion)
        local addTaskFunc = function(group)
            group:AddTask(uriPrefixStr, self._infoPath)
        end
        self.UpdateManager:DownloadFiles(addTaskFunc,
            function()
                local time = XLaunchConst.GetRunTime() - self._StartTime
                XLaunchConst.RecordFileMark("merge_patch_info", 1, self.ModuleUpdateInfo:GetIndexSize(), time, 1)
                self:LoadMergePatchInfo()
            end,
            function()
                self:OnFinish()
            end, XLaunchConst.EmptyFunc, true)
    end
end

---@override XModuleUpdateStateBase.OnFinish
function XModuleUpdateStateInitMergePatchInfo:LoadMergePatchInfo()
    local mergePatchByte = XLaunchConst.ReadAllBytes(self._infoPath)
    local mergePatchInfoData = XMessagePack.Decode(mergePatchByte)
    if not mergePatchInfoData then
        if CsFile.Exists(self._infoPath) then
            -- 删除失败也继续执行重试次数判断，避免异常中断状态。
            local ok, errorInfo = PCall(CsFile.Delete, self._infoPath)
            if not ok then
                CsLog.Warning("[InitMergePatchInfo] Delete failed: "
                    .. self._infoPath .. ", error: " .. ToString(errorInfo))
            end
        end
        self._tryMaxCount = self._tryMaxCount - 1
        if self._tryMaxCount <= 0 then
            self:OnFinish()
        else
            self:OnEnter()
        end
        return
    end
    local infos = mergePatchInfoData["Groups"] or XLaunchConst.EmptyTable
    self.UpdateManager.MergePatchInfo = infos
    self:OnFinish()
end

return XModuleUpdateStateInitMergePatchInfo
