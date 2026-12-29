----------------------------------------------------------------------------------------------------
-- XModuleUpdateStateInitLocalIndex.lua
-- description: 模块更新 - 初始化本地Index状态
-- Created by liang qian
-- --------------------------------------------------------------------------------------------------

local CsFile = CS.System.IO.File
local XModuleUpdateStateBase = require("XLaunchUpdate/XModuleUpdateState/XModuleUpdateStateBase")

---@class XModuleUpdateStateInitLocalIndex : XModuleUpdateStateBase
local XModuleUpdateStateInitLocalIndex = XLaunchConst.CreateMetaTable("XModuleUpdateStateInitLocalIndex", XModuleUpdateStateBase)

---@override XModuleUpdateStateBase.OnEnter
function XModuleUpdateStateInitLocalIndex:OnEnter()
    -- log
    CS.XLog.Debug(
        string.format("[XModuleUpdateStateInitLocalIndex] OnEnter %s %s -> %s, %s", 
        self.ModuleUpdateInfo.ResFileType, 
        self.ModuleUpdateInfo.OldVersion, 
        self.ModuleUpdateInfo.NewVersion,
        self.ModuleUpdateInfo:GetTempVersion())
    )

    -- 先获取持久化目录Index
    local indexPath = self.ModuleUpdateInfo.DocumentIndex
    local normalIndexTable, dlcIndexTable, shaderABList, baseABList, firstPackageResIdList
    -- 本地index读取校验
    local isLoadLocalIndex = false
    local sha1 = self.ModuleUpdateInfo:GetSha1()
    if CsFile.Exists(indexPath) then
        if self.ModuleUpdateInfo:HasUpdated() or XLaunchConst.ForceUpdate then
            isLoadLocalIndex = true
        else
            -- 非更新需要确定index准确性，根据本地index修复文件
            if not XLaunchConst.IsNilOrEmpty(sha1) then
                isLoadLocalIndex = CS.XFileTool.CheckSha1(indexPath, sha1)
            end
        end
    end
    CS.XLog.Debug("[XModuleUpdateStateInitLocalIndex] isLoadLocalIndex: " .. tostring(isLoadLocalIndex))
    if isLoadLocalIndex then
        normalIndexTable, dlcIndexTable, shaderABList, baseABList, firstPackageResIdList = self.UpdateManager:LoadIndexTable(indexPath, true)
        self.UpdateManager.NewVersionDlcIndexTable = dlcIndexTable
        self.UpdateManager.ShaderABList = shaderABList
        self.UpdateManager.BaseABList = baseABList
        self.UpdateManager.FirstPackageResIdList = firstPackageResIdList
        self.UpdateManager:SetUpdateCheckTable(normalIndexTable)
        self.UpdateManager:SetTargetIndexMap(normalIndexTable)
    else
        normalIndexTable = {}
        self.ModuleUpdateInfo:SetUpdateStatue(true)
    end

    -- 更新需要
    self.UpdateManager.LocalIndexTable = normalIndexTable
    self:OnFinish()
end

return XModuleUpdateStateInitLocalIndex
