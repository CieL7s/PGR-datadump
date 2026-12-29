----------------------------------------------------------------------------------------------------
-- XModuleUpdateStateInitPackageIndex.lua
-- description: 模块更新 - 初始化包内Index状态
-- Created by liang qian
-- --------------------------------------------------------------------------------------------------

local XModuleUpdateStateBase = require("XLaunchUpdate/XModuleUpdateState/XModuleUpdateStateBase")

local CsLog = CS.XLog
local StringFormat = string.format

---@class XModuleUpdateStateInitPackageIndex : XModuleUpdateStateBase
local XModuleUpdateStateInitPackageIndex = XLaunchConst.CreateMetaTable("XModuleUpdateStateInitPackageIndex", XModuleUpdateStateBase)

---@override XModuleUpdateStateBase.OnEnter
function XModuleUpdateStateInitPackageIndex:OnEnter()
    local packageIndexTable, originSet
    if self.UpdateManager:IsPackageCheckMode() then
        local originPath = self.ModuleUpdateInfo:GetOriginIndexPath()
        local tempPath = self.ModuleUpdateInfo:GetTempIndexPath()
        -- 包内index + 旧包内文件集合快照比对（换包时 originSet 非空）
        packageIndexTable, originSet = self.UpdateManager:LoadIndexTableAndCheck(self.ModuleUpdateInfo.ApplicationIndex, originPath, tempPath)
    else
        packageIndexTable = self.UpdateManager:LoadIndexTable(self.ModuleUpdateInfo.ApplicationIndex, true)
    end
    
    -- 包体内判断
    -- 契约防御：旧版LoadIndexTableAndCheck的第二返回值是快照原始字节string（新旧代码混搭时会出现），
    -- 非table一律按"未换包"处理并落Error日志，避免InitPackageIndexMerge中next()抛异常中断更新流程
    local originSetType = type(originSet)
    if originSetType ~= "table" then
        if originSet ~= nil then
            CsLog.Warning(StringFormat("[XModuleUpdateStateInitPackageIndex] originSet invalid type: %s, reset to nil", originSetType))
        end
        originSet = nil
    end
    self.UpdateManager.OriginIndexTable = originSet
    self.UpdateManager.PackageIndexTable = packageIndexTable
    self.UpdateManager:SetUpdateCheckTable(packageIndexTable)
    self.UpdateManager:SetTargetIndexMap(packageIndexTable)

    self:OnFinish()
end

return XModuleUpdateStateInitPackageIndex
