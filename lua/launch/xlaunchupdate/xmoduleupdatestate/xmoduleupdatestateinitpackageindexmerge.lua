----------------------------------------------------------------------------------------------------
-- XModuleUpdateStateInitPackageIndexMerge.lua
-- description: 模块更新 - 初始化包内Index状态
-- Created by liang qian
-- --------------------------------------------------------------------------------------------------

local XModuleUpdateStateBase = require("XLaunchUpdate/XModuleUpdateState/XModuleUpdateStateBase")

---@class XModuleUpdateStateInitPackageIndexMerge : XModuleUpdateStateBase
local XModuleUpdateStateInitPackageIndexMerge = XLaunchConst.CreateMetaTable("XModuleUpdateStateInitPackageIndexMerge", XModuleUpdateStateBase)

---@override XModuleUpdateStateBase.OnEnter
function XModuleUpdateStateInitPackageIndexMerge:OnEnter()
    -- 包体内判断：旧包内(flag==0) 且 新包外(flag==1) 的文件，换包后物理消失需要重新下载
    local originSet = self.UpdateManager.OriginIndexTable
    if originSet == nil or type(originSet) ~= "table" or next(originSet) == nil then
        self:OnFinish()
        return
    end

    local packageIndexTable = self.UpdateManager.PackageIndexTable
    local needDownload = {}
    local XFileInfoFlagIndex = XLaunchConst.XFileInfoFlagIndex
    for fileName, packageInfo in pairs(packageIndexTable) do
        if packageInfo[XFileInfoFlagIndex] == 1 and originSet[fileName] then
            needDownload[fileName] = true
        end
    end
    self.UpdateManager.PackageNeedDownload = needDownload

    self:OnFinish()
end

return XModuleUpdateStateInitPackageIndexMerge
