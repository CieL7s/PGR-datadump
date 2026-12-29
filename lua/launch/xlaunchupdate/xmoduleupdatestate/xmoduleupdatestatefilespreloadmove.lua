----------------------------------------------------------------------------------------------------
-- XModuleUpdateStateFilesPreloadMove.lua
-- description: 模块更新 - Patch文件合并
-- Created by liang qian
-- --------------------------------------------------------------------------------------------------

local CsTool = CS.XTool
local CsApplication = CS.XApplication
local CsDirectory = CS.System.IO.Directory

local XModuleUpdateStateBase = require("XLaunchUpdate/XModuleUpdateState/XModuleUpdateStateBase")

---@class XModuleUpdateStateFilesPreloadMove : XModuleUpdateStateBase
local XModuleUpdateStateFilesPreloadMove = XLaunchConst.CreateMetaTable("XModuleUpdateStateFilesPreloadMove", XModuleUpdateStateBase)

---@override XModuleUpdateStateBase.OnEnter
function XModuleUpdateStateFilesPreloadMove:OnEnter()
    local abFilePath = self.ModuleUpdateInfo:GetPredownloadAbPath()
    if not CsDirectory.Exists(abFilePath) then
        CS.XLog.Debug("[XModuleUpdateStateFilesPreloadMove] move ab not exist: " .. abFilePath)
        self:OnFinish()
        return
    end

    local paths = {}
    local count = 0
    local moveAbMap = self.UpdateManager:GetDownloadABMap()
    local localFileList = CS.XFileTool.GetFileNames(abFilePath)
    for i = 0, localFileList.Count - 1 do
        local fileName = localFileList[i]
        if moveAbMap[fileName] then
            local path = string.format("%s/%s", abFilePath, fileName)
            count = count + 1
            paths[count] = path
        end
    end

    CS.XLog.Debug("[XModuleUpdateStateFilesPreloadMove] move ab count: " .. count)
    if count <= 0 then
        self:OnFinish()
        return
    end

    -- 应用预下载文件
    CS.XGameEventManager.Instance:Notify(CS.XEventId.EVENT_LAUNCH_START_DOWNLOAD, count, false, CsApplication.GetText("FileManage") .. "(%d/%d)")

    local downloadAbPath = self.ModuleUpdateInfo:GetDownloadAbFilePath()
    if not CsDirectory.Exists(downloadAbPath) then
        CsDirectory.CreateDirectory(downloadAbPath)
    end
    local moveHelper = CS.XFileMoveHelper(downloadAbPath, true)
    moveHelper:SetFiles(paths)
    moveHelper:StartMoveFiles()
    CS.XLog.Debug("[XModuleUpdateStateFilesPreloadMove] StartMoveFiles")
    CsTool.WaitCoroutinePerFrame(moveHelper, function(isComplete)
        if isComplete then
            if moveHelper.HasError then
                self:OnFinish()
                CsDirectory.Delete(abFilePath, true)
            else
                self.UpdateManager:UpdateProgress(1)
                CsDirectory.Delete(abFilePath, true)
                for _, value in pairs(paths) do
                    self.UpdateManager:WriteDownloadCache(value)
                end
                self:OnFinish()
            end
        else
            local progress = moveHelper.Progress
            self.UpdateManager:UpdateProgress(progress)
        end
    end)
end

return XModuleUpdateStateFilesPreloadMove
