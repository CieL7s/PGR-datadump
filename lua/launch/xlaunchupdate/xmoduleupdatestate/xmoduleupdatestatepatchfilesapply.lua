----------------------------------------------------------------------------------------------------
-- XModuleUpdateStatePatchFilesApply.lua
-- description: 模块更新 - 应用Patch文件
-- Created by liang qian
-- --------------------------------------------------------------------------------------------------

local CsLog = CS.XLog
local CsDirectory = CS.System.IO.Directory
local CsFile = CS.System.IO.File
local CsApplication = CS.XApplication

local XModuleUpdateStateBase = require("XLaunchUpdate/XModuleUpdateState/XModuleUpdateStateBase")

---@class XModuleUpdateStatePatchFilesApply : XModuleUpdateStateBase
local XModuleUpdateStatePatchFilesApply = XLaunchConst.CreateMetaTable("XModuleUpdateStatePatchFilesApply", XModuleUpdateStateBase)

function XModuleUpdateStatePatchFilesApply:IsEnter()
    -- 源目录索引，对应OnEnter中AddSrcDir的顺序
    local SRC_DIR_DOCUMENT = 0    -- 包外资源目录(document)
    local SRC_DIR_APPLICATION = 1 -- 包内资源目录(application)
    self._isMobile = CS.UnityEngine.Application.isMobilePlatform
    local allPatchMap = self.UpdateManager:GetPatchMap()
    self._totalPatchFileCount = 0
    self._patchMap = {}

    local XFileInfoVersionIndex = XLaunchConst.XFileInfoVersionIndex
    local XFileInfoSha1Index = XLaunchConst.XFileInfoSha1Index
    for fileName, patchInfo in pairs(allPatchMap) do
        if not self.UpdateManager:IsPatchFile(fileName) then
            local useInner = false
            if not self._isMobile then
                useInner = self.UpdateManager:IsInnerResourceByVersion(fileName, patchInfo.OldVersion)
                if not useInner then
                    local info = self.UpdateManager.LocalIndexTable[fileName]
                    if info then
                        local oldSha1 = info[XFileInfoSha1Index]
                        if self.UpdateManager:IsInnerResource(fileName, oldSha1) then
                            useInner = patchInfo.OldVersion == info[XFileInfoVersionIndex]
                        end
                    end
                end
            end
            if useInner then
                self._patchMap[fileName] = SRC_DIR_APPLICATION
                self._totalPatchFileCount = self._totalPatchFileCount + 1
            elseif self.UpdateManager.LocalCacheMap[fileName] then
                self._patchMap[fileName] = SRC_DIR_DOCUMENT
                self._totalPatchFileCount = self._totalPatchFileCount + 1
            else
                -- 旧文件信息缺失，或mobile平台包内文件(安卓包内为apk内部路径，native无法读取)：不patch，转整包下载
                self.UpdateManager:AddDownloadABMap(fileName)
            end
        end
    end
    return self._totalPatchFileCount > 0
end

---@override XModuleUpdateStateBase.OnEnter
function XModuleUpdateStatePatchFilesApply:OnEnter()
    CsLog.Debug(string.format("OnEnter ApplyPatch %d files", self._totalPatchFileCount))
    local DownloadAbPath = self.ModuleUpdateInfo:GetDownloadAbFilePath()
    if not CsDirectory.Exists(DownloadAbPath) then
        CsDirectory.CreateDirectory(DownloadAbPath)
    end

    local DocumentFilePath = self.ModuleUpdateInfo:GetDocumentFilePath()
    -- 预下载合并路径不一样
    local DownloadPatchPath = self.ModuleUpdateInfo:GetMergePatchFilePath()
    CS.XGameEventManager.Instance:Notify(CS.XEventId.EVENT_LAUNCH_START_DOWNLOAD, self._totalPatchFileCount, false, CsApplication.GetText("ApplyPatch") .. "(%d/%d)") -- 解压资源
    self.UpdateManager:UpdateProgress(0)

    local hdiffManager = CS.HDiffPatch.HDiffManager.Instance
    local srcPath = string.format("%s/%s", DocumentFilePath, self.UpdateManager.ResFileType)
    hdiffManager:SetDirectories(srcPath, DownloadPatchPath, DownloadAbPath)

    local group = hdiffManager:CreateGroup()
    group:AddSrcDir(srcPath)
    group:AddSrcDir(self.ModuleUpdateInfo:GetApplicationFilePathWithType())

    local XFileInfoSizeIndex = XLaunchConst.XFileInfoSizeIndex
    local XFileInfoSha1Index = XLaunchConst.XFileInfoSha1Index
    self._cnt = 0
    self._size = 0
    for fileName, srcDirIndex in pairs(self._patchMap) do
        local info = self.UpdateManager:GetFileInfoByPath(fileName)
        local size = info[XFileInfoSizeIndex]
        local sha1 = info[XFileInfoSha1Index]
        -- 源目录已在IsEnter中根据旧文件位置确定，sha1/size为新版本信息用于产物校验
        group:AddTaskByFileName(fileName, sha1, size, srcDirIndex)
        self._cnt = self._cnt + 1
        self._size = self._size + size
    end
    self.UpdateManager:AddProgressPart(2)
    group.OnVerifyProgressChanged = function(processedCnt, totalCount, groupId)
        local progress = self.UpdateManager:GetApplyProgress(processedCnt / totalCount, 1)
        self.UpdateManager:UpdateProgress(progress)
    end
    group.OnPatchProgressChanged = function(processedCnt, totalCount, groupId)
        local progress = self.UpdateManager:GetApplyProgress(processedCnt / totalCount, 0) 
        self.UpdateManager:UpdateProgress(progress)
    end
    if not self.ModuleUpdateInfo:IsPredownloadDownloadStatus() then
        group.OnTaskCompleted = function(fileName)
            -- CsLog.Debug(string.format("ApplyPatch %s Finish", fileName))
            self.UpdateManager:WritePatchCache(fileName)
        end
    end
    if not self.ModuleUpdateInfo:IsPredownloadStatus() then
        group.OnTaskFailedCallback = function(fileName)
            -- 重启时会按文件名识别下载缓存，先清理失败的 Patch 产物。
            local outputPath = string.format("%s/%s", DownloadAbPath, fileName)
            if CsFile.Exists(outputPath) then
                local ok, err = pcall(CsFile.Delete, outputPath)
                if not ok then
                    CsLog.Warning(string.format("[HDiff] Failed to delete Patch output %s, error=%s", outputPath, tostring(err)))
                end
            end
            self.UpdateManager:AddDownloadABMap(fileName, true)
        end
    end
    group.OnStateChanged = function(id, state)
        -- CsLog.Debug(string.format("ApplyPatch OnStateChanged %d", state))
        if state == 2 then
            CS.XGameEventManager.Instance:Notify(CS.XEventId.EVENT_LAUNCH_START_DOWNLOAD, self._totalPatchFileCount, false, CsApplication.GetText("Verifying")) -- 解压资源
        end
        if state == 3 or state == 4 then
            local cost = self.UpdateManager:EndProfile("ApplyPatch")
            local dict = {
                ["version"] = CS.XRemoteConfig.DocumentVersion,
                ["cnt"] = self._cnt,
                ["size"] = self._size,
                ["mode"] = "patch_apply",
                ["time_cost"] = cost,
                ["svn_version"] = self.ModuleUpdateInfo:GetNewVersion(),
                ["is_preload"] = self.ModuleUpdateInfo:IsPredownloadStatus(),
            }
            self.UpdateManager:DoRecord(dict, "80039", "UpdateModulePatch")
            CS.HDiffPatch.HDiffManager.Release()
            self:OnFinish()
        end
    end
    local dict = {
        ["version"] = CS.XRemoteConfig.DocumentVersion,
        ["cnt"] = self._cnt,
        ["size"] = self._size,
        ["mode"] = "patch_apply_start",
        ["time_cost"] = 0,
        ["svn_version"] = self.ModuleUpdateInfo:GetNewVersion(),
        ["is_preload"] = self.ModuleUpdateInfo:IsPredownloadStatus(),
    }
    self.UpdateManager:DoRecord(dict, "80039", "UpdateModulePatch")
    self.UpdateManager:StartProfile("ApplyPatch")
    hdiffManager:StartGroup(group)

    -- ios error卡住
    if CS.UnityEngine.Application.platform == CS.UnityEngine.RuntimePlatform.IPhonePlayer then
        CS.HDiffPatch.HDiffLog.LogErrorAction = CS.HDiffPatch.HDiffLog.LogWarningAction
    end
end

return XModuleUpdateStatePatchFilesApply
