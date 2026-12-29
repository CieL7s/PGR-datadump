----------------------------------------------------------------------------------------------------
-- XModuleUpdateStateListPredownloadNormal.lua
-- description: 模块更新 - 预下载获取处理列表
-- Created by liang qian
-- --------------------------------------------------------------------------------------------------

local XModuleUpdateStateBase = require("XLaunchUpdate/XModuleUpdateState/XModuleUpdateStateBase")

-- 预下载可能中途退出, end_index 和补丁清单不代表对应文件已下载完成.
local function GetPreloadedPatchFiles(patchPath)
    local files = {}
    if CS.System.IO.Directory.Exists(patchPath) then
        local names = CS.XFileTool.GetFileNames(patchPath)
        for i = 0, names.Count - 1 do
            files[names[i]] = true
        end
    end
    return files
end

---@class XModuleUpdateStateListPredownloadNormal : XModuleUpdateStateBase
local XModuleUpdateStateListPredownloadNormal = XLaunchConst.CreateMetaTable("XModuleUpdateStateListPredownloadNormal", XModuleUpdateStateBase)

---@override XModuleUpdateStateBase.OnEnter
function XModuleUpdateStateListPredownloadNormal:OnEnter()
    self.LocalCacheMap = self.UpdateManager.LocalCacheMap or XLaunchConst.EmptyTable
    -- preindex和remoteindex对比，获取操作列表
    self:CollectInfo(self.UpdateManager.LocalIndexTable, self.UpdateManager.PreIndexTable, self.UpdateManager:GetTargetIndexMap())
    self:OnFinish()
end

-- 收集热更数据
function XModuleUpdateStateListPredownloadNormal:CollectInfo(localIndexTable, preIndexTable, newIndexTable)
    local oldAssetMap = localIndexTable
    local preAssetMap = preIndexTable
    local patchFiles = GetPreloadedPatchFiles(self.ModuleUpdateInfo:GetMergePatchFilePath())
    local missingPatchCount = 0

    local XFileInfoSha1Index = XLaunchConst.XFileInfoSha1Index
    local XFileInfoVersionIndex = XLaunchConst.XFileInfoVersionIndex
    local XFileInfoPatchVersionListIndex = XLaunchConst.XFileInfoPatchVersionListIndex
    local XFileInfoFlagIndex = XLaunchConst.XFileInfoFlagIndex
    for fileName, newInfo in pairs(newIndexTable) do
        local newSha1 = newInfo[XFileInfoSha1Index]
        local newVersion = newInfo[XFileInfoVersionIndex]
        -- 不是包内才需要下载
        if not self.UpdateManager:IsInnerResource(fileName, newSha1) then
            -- 预下载是否存在
            local preInfo = preAssetMap[fileName]
            if preInfo then
                local isNeedUse = preInfo[XFileInfoSha1Index] == newSha1 and preInfo[XFileInfoFlagIndex] == 1
                -- 判断是否需要更新（预下载和最新版本一致就用预下载）
                if isNeedUse then
                    -- 旧获取去判断能否patch
                    local oldPreInfo = oldAssetMap[fileName]
                    if oldPreInfo then
                        local oldVersion = oldPreInfo[XFileInfoVersionIndex]
                        -- preindex资源如果可以找到当前到patch的版本，就使用patch
                        local patchVersionList = preInfo[XFileInfoPatchVersionListIndex]
                        local isAbUpdate = true
                        for _, patchVersion in pairs(patchVersionList) do
                            if patchVersion == oldVersion then
                                isAbUpdate = false
                                break
                            end
                        end
                        if isAbUpdate or not self.LocalCacheMap[fileName] then
                            self.UpdateManager:AddDownloadABMap(fileName)
                        elseif not patchFiles[fileName .. XLaunchConst.PatchExt] and not self.UpdateManager:IsDownloadFile(fileName) then
                            -- 已有合成产物仍交给 HDiff 校验. 缺少补丁和产物时, 尝试搬移预下载的完整 AB, 缺口由正式更新补齐.
                            missingPatchCount = missingPatchCount + 1
                            self.UpdateManager:AddDownloadABMap(fileName)
                        else
                            self.UpdateManager:AddPatchInfo(fileName, oldVersion, newVersion)
                        end
                    else
                        self.UpdateManager:AddDownloadABMap(fileName)
                    end
                end
            end
        end
    end
    if missingPatchCount > 0 then
        CS.XLog.Debug(string.format("[PreApply] 跳过未下载的补丁: %d", missingPatchCount))
    end
end


return XModuleUpdateStateListPredownloadNormal
