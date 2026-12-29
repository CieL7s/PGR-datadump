----------------------------------------------------------------------------------------------------
-- XModuleUpdateStateTempCheckFileAndDelete.lua
-- description: 模块更新 - 初始化本地Index状态
-- Created by liang qian
-- --------------------------------------------------------------------------------------------------

local XModuleUpdateStateBase = require("XLaunchUpdate/XModuleUpdateState/XModuleUpdateStateBase")

local CsEventId = CS.XEventId
local CsLog = CS.XLog
local CsTool = CS.XTool
local CsApplication = CS.XApplication
local CsGameEventManager = CS.XGameEventManager
local StringFormat = string.format
local MathMin = math.min
local ToString = tostring
local VERIFY_THREAD_COUNT = 7
local PlayerPrefs = CS.Haru.Sqlite.Storage.PlayerPrefs

---@class XModuleUpdateStateTempCheckFileAndDelete : XModuleUpdateStateBase
local XModuleUpdateStateTempCheckFileAndDelete = XLaunchConst.CreateMetaTable("XModuleUpdateStateTempCheckFileAndDelete", XModuleUpdateStateBase)

---@override XModuleUpdateStateBase.OnEnter
function XModuleUpdateStateTempCheckFileAndDelete:OnEnter()
    self.checkKey = "XModuleUpdateStateTempCheckFileAndDelete"
    local isFinishCheck = PlayerPrefs.GetInt(self.checkKey, 0) == 1
    if isFinishCheck then
        self:OnFinishAllProcess()
        return
    end

    self._XLaunchDlcManager = require("XLaunchDlcManager")
    -- local XFileInfoSha1Index = XLaunchConst.XFileInfoSha1Index
    local XFileInfoSizeIndex = XLaunchConst.XFileInfoSizeIndex
    local indexTable = self.UpdateManager.LocalCacheMap
    local CsFileVerifier = CS.XHaruDownloader.XFileVerifier
    local verifier = CsFileVerifier()
    local totalCount = 0

    local map = {}
    for fileName, _ in pairs(indexTable) do
        local info = self.UpdateManager:GetFileInfoByPath(fileName)
        if info then
            -- local sha1 = info[XFileInfoSha1Index]
            local size = info[XFileInfoSizeIndex]
            verifier:AddTask(fileName, size)--, sha1)
            totalCount = totalCount + 1
        else
            map[fileName] = true
            self._XLaunchDlcManager.WriteDownloadCache(fileName, false, true, true)
        end
    end

    if totalCount <= 0 then
        verifier:Clear()
        self:DeleteInvalidFiles(map)
        return
    end

    verifier:SetRootDirectory(self.ModuleUpdateInfo:GetDocumentFilePathWithResType())
    CsGameEventManager.Instance:Notify(CsEventId.EVENT_LAUNCH_START_DOWNLOAD, totalCount, false, CsApplication.GetText("Verifying"))
    self.UpdateManager:UpdateProgress(0)
    verifier:Start(VERIFY_THREAD_COUNT)

    CsTool.WaitCoroutinePerFrame(verifier, function(isComplete)
        if isComplete then
            if verifier.HasError then
                CsLog.Error(StringFormat("[FilesCheck] file verifier error:%s", ToString(verifier.ErrorInfo)))
            end
            
            local invalidFileNames = verifier:GetInvalidFileNames()
            for i = 0, invalidFileNames.Length - 1 do
                local fileName = invalidFileNames[i]
                map[fileName] = true
                self._XLaunchDlcManager.WriteDownloadCache(fileName, false, true, true)
            end
            self.UpdateManager:UpdateProgress(1)
            verifier:Clear()
            self:DeleteInvalidFiles(map)
        else
            self.UpdateManager:UpdateProgress(MathMin(1, verifier.Progress))
        end
    end)
end

-- 删除无效文件
function XModuleUpdateStateTempCheckFileAndDelete:DeleteInvalidFiles(deleteCache)
    if not deleteCache or not next(deleteCache) then
        self:OnFinishAllProcess()
        return
    end

    local totalCount = 0
    local CsXFileDelete = CS.XHaruDownloader.XFileDelete
    local deleter = CsXFileDelete()
    deleter:SetRootPath(self.ModuleUpdateInfo:GetDocumentFilePathWithResType())
    for fileName, _ in pairs(deleteCache) do
        deleter:AddTask(fileName)
        totalCount = totalCount + 1
    end
    deleter:Start(4)

    CsGameEventManager.Instance:Notify(CsEventId.EVENT_LAUNCH_START_DOWNLOAD, totalCount, false, CsApplication.GetText("Verifying"))
    self.UpdateManager:UpdateProgress(0)
    CsTool.WaitCoroutinePerFrame(deleter, function(isComplete)
        if isComplete then
            if deleter.HasError then
                CsLog.Error(StringFormat("[DeleteInvalidFiles] file deleter error:%s", deleter.ErrorInfo))
            end

            self.UpdateManager:UpdateProgress(1)
            deleter:Clear()
            self:OnFinishAllProcess()
        else
            self.UpdateManager:UpdateProgress(MathMin(1, deleter.Progress))
        end
    end)
end

function XModuleUpdateStateTempCheckFileAndDelete:OnFinishAllProcess()
    PlayerPrefs.SetInt(self.checkKey, 1)
    self:OnFinish()
end

return XModuleUpdateStateTempCheckFileAndDelete
