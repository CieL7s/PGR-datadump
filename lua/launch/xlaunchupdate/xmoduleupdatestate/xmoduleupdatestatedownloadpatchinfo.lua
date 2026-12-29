----------------------------------------------------------------------------------------------------
-- XModuleUpdateStateDownloadPatchInfo.lua
-- description: 模块更新 - 下载patch info文件读取
-- Created by liang qian
-- --------------------------------------------------------------------------------------------------

local CsFile = CS.System.IO.File
local CsApplication = CS.XApplication

-- XDownloader 按 DownloadSource 复用缓冲区，同一编号不能并发使用。
local MAX_CONCURRENT_DOWNLOADS = 3

local XModuleUpdateStateBase = require("XLaunchUpdate/XModuleUpdateState/XModuleUpdateStateBase")

---@class XModuleUpdateStateDownloadPatchInfo : XModuleUpdateStateBase
local XModuleUpdateStateDownloadPatchInfo = XLaunchConst.CreateMetaTable("XModuleUpdateStateDownloadPatchInfo", XModuleUpdateStateBase)

---@override XModuleUpdateStateBase.OnEnter
function XModuleUpdateStateDownloadPatchInfo:OnEnter()
    self._PatchInfoCount = 0
    self._StartTime = XLaunchConst.GetRunTime()
    XLaunchConst.RecordFileMark("patch_info", 0, 0, 0, 0)
    self:_DownloadPatchInfoFiles(self.UpdateManager.PatchJsonTable)
end


-- 下载PatchInfo文件
function XModuleUpdateStateDownloadPatchInfo:_DownloadPatchInfoFiles(patchJsonTable)
    if not patchJsonTable or not next(patchJsonTable) then
        self:OnFinish()
        return
    end

    local pendingFiles = {}
    for oldVersion, newVersionDataList in pairs(patchJsonTable) do
        for newVersion, _ in pairs(newVersionDataList) do
            local path = self.ModuleUpdateInfo:GetPatchInfoPath(oldVersion, newVersion)
            if not CsFile.Exists(path) then
                local documentUrl = self.ModuleUpdateInfo:GetUrlByVersion(newVersion)
                local url = string.format("%s/%s/splitPatch/%s.json", documentUrl, newVersion, oldVersion)
                pendingFiles[#pendingFiles + 1] = { Url = url, Path = path }
                self._PatchInfoCount = self._PatchInfoCount + 1
            end
        end
    end

    if #pendingFiles == 0 then
        self:_CheckPatchInfo(patchJsonTable)
        return
    end

    local availableSources = {}
    for source = 0, MAX_CONCURRENT_DOWNLOADS - 1 do
        availableSources[#availableSources + 1] = source
    end

    if XLaunchConst.UseUriPrefixDownloaderSingleFile then
        local nextIndex = 1
        local activeCount = 0
        local hasFailure = false
        local isScheduling = false
        local schedule
        schedule = function()
            if isScheduling then return end
            isScheduling = true

            while nextIndex <= #pendingFiles and #availableSources > 0 do
                local file = pendingFiles[nextIndex]
                nextIndex = nextIndex + 1
                local source = availableSources[#availableSources]
                availableSources[#availableSources] = nil
                activeCount = activeCount + 1

                local function onComplete(success)
                    if not success then hasFailure = true end
                    activeCount = activeCount - 1
                    availableSources[#availableSources + 1] = source
                    schedule()
                end

                XLaunchConst.DownloadSingleFileByUriPrefixDownloader(file.Url, file.Path,
                    function() onComplete(true) end,
                    function() onComplete(false) end,
                    nil, nil, file.Path, true, source)
            end

            isScheduling = false
            if nextIndex > #pendingFiles and activeCount == 0 then
                if hasFailure then
                    XLaunchConst.ShowStartErrorDialog("FileManagerInitFileTableDownloadError", nil,
                        function() self:_DownloadPatchInfoFiles(patchJsonTable) end, CsApplication.GetText("Retry"))
                else
                    self:_CheckPatchInfo(patchJsonTable)
                end
            end
        end
        schedule()
    else
        local addTaskFunc = function(group)
            for oldversion, newVersionDataList in pairs(patchJsonTable) do
                for newVersion, _ in pairs(newVersionDataList) do
                    local path = self.ModuleUpdateInfo:GetPatchInfoPath(oldversion, newVersion)
                    if not CsFile.Exists(path) then
                        local DocumentUrl = self.ModuleUpdateInfo:GetUrlByVersion(newVersion)
                        local url = string.format("%s/%s/splitPatch/%s.json", DocumentUrl, newVersion, oldversion)
                        group:AddTask(url, path)
                    end
                end
            end
        end
        self.UpdateManager:DownloadFiles(addTaskFunc, 
            function() self:_CheckPatchInfo(patchJsonTable) end, nil, 
            XLaunchConst.EmptyFunc, true)
    end
end

-- 检查PatchInfo文件是否存在
function XModuleUpdateStateDownloadPatchInfo:_CheckPatchInfo(patchJsonTable)
    local failList = {}
    for oldversion, newVersionDataList in pairs(patchJsonTable) do
        for newVersion, data in pairs(newVersionDataList) do
            if not data.IsInit then
                local path = self.ModuleUpdateInfo:GetPatchInfoPath(oldversion, newVersion)
                local jsonData = XLaunchConst.LoadJsonFile(path)
                if not jsonData then
                    CsFile.Delete(path)
                    -- 保持与 PatchJsonTable 相同的两层结构：failList[oldVersion][newVersion] = data
                    failList[oldversion] = failList[oldversion] or {}
                    failList[oldversion][newVersion] = data
                else
                    for fileName, _ in pairs(data.Patchs) do
                        local patchInfo = jsonData[fileName]
                        if not patchInfo then
                            self.UpdateManager:AddDownloadABMap(fileName)
                        else
                            patchInfo.OldVersion = oldversion
                            patchInfo.NewVersion = newVersion
                            patchInfo.FileName = fileName
                            self.UpdateManager:AddDownloadPatchMap(fileName, patchInfo)
                        end
                    end
                    data.IsInit = true
                end
            end
        end
    end
    if next(failList) then
        self:_DownloadPatchInfoFiles(failList)
    else
        local time = XLaunchConst.GetRunTime() - self._StartTime
        XLaunchConst.RecordFileMark("patch_info", self._PatchInfoCount, 0, time, 1)
        self:OnFinish()
    end
end

return XModuleUpdateStateDownloadPatchInfo
