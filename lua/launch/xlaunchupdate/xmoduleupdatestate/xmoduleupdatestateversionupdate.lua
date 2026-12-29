----------------------------------------------------------------------------------------------------
-- XModuleUpdateStateVersionUpdate.lua
-- description: 模块更新 - 更新版本信息
-- Created by liang qian
-- --------------------------------------------------------------------------------------------------

local XModuleUpdateStateBase = require("XLaunchUpdate/XModuleUpdateState/XModuleUpdateStateBase")

---@class XModuleUpdateStateVersionUpdate : XModuleUpdateStateBase
local XModuleUpdateStateVersionUpdate = XLaunchConst.CreateMetaTable("XModuleUpdateStateVersionUpdate", XModuleUpdateStateBase)

---@override XModuleUpdateStateBase.OnEnter
function XModuleUpdateStateVersionUpdate:OnEnter()
    local CsFile = CS.System.IO.File
    -- 更新版本信息
    if self.ModuleUpdateInfo:HasUpdated() then
        local DocumentIndexFilePath = self.ModuleUpdateInfo.DocumentIndex
        local DownloadIndexFilePath = self.ModuleUpdateInfo:GetDownloadIndexPath()
        if CsFile.Exists(DownloadIndexFilePath) then
            if CsFile.Exists(DocumentIndexFilePath) then
                CsFile.Delete(DocumentIndexFilePath)
            end
            CsFile.Move(DownloadIndexFilePath, DocumentIndexFilePath)
        end
        self.ModuleUpdateInfo:DeleteTempVersionCache()

        -- 解锁cache
        self.UpdateManager:ClearCache()
        XLaunchConst.SetKeyValue(XLaunchConst.IsUpdateKey, true)

        -- 有更新完成版本设置
        self.ModuleUpdateInfo:UpdateVersion()
    end

    if self.UpdateManager:IsPackageCheckMode() then
        -- 换包数据落盘：包内文件集合快照（temp写入 + move覆盖）
        self.UpdateManager:SavePackageSetSnapshot()
    end

    -- 清理
    self.ModuleUpdateInfo:DeleteAllCache()
    self:OnFinish()
end

return XModuleUpdateStateVersionUpdate
