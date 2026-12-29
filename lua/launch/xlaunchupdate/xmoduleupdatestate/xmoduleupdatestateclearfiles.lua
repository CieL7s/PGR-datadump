----------------------------------------------------------------------------------------------------
-- XModuleUpdateStateClearFiles.lua
-- description: 模块更新 - 清理文件
-- Created by liang qian
-- --------------------------------------------------------------------------------------------------

local XModuleUpdateStateBase = require("XLaunchUpdate/XModuleUpdateState/XModuleUpdateStateBase")

local CsLog = CS.XLog
local CsTool = CS.XTool
local CsEventId = CS.XEventId
local CsApplication = CS.XApplication
local CsGameEventManager = CS.XGameEventManager
local CsXFileDelete = CS.XHaruDownloader.XFileDelete
local StringFormat = string.format
local MathMin = math.min

---@class XModuleUpdateStateClearFiles : XModuleUpdateStateBase
local XModuleUpdateStateClearFiles = XLaunchConst.CreateMetaTable("XModuleUpdateStateClearFiles", XModuleUpdateStateBase)

---@override XModuleUpdateStateBase.OnEnter
function XModuleUpdateStateClearFiles:OnEnter()
    if not self.ModuleUpdateInfo:HasUpdated() then
        self:OnFinish()
        return
    end

    local XLaunchDlcManager = require("XLaunchDlcManager")
    local deleteCache = {}
    local localIndexTable = self.UpdateManager.LocalIndexTable
    local newIndexTable = self.UpdateManager:GetTargetIndexMap()
    local localCacheMap = self.UpdateManager.LocalCacheMap
    local XFileInfoSizeIndex = XLaunchConst.XFileInfoSizeIndex
    local totalCount = 0
    for fileName, _ in pairs(localCacheMap) do
        if not self.UpdateManager:IsDownloadFile(fileName) and not self.UpdateManager:IsPatchFile(fileName) then
            local oldInfo = localIndexTable[fileName]
            local newInfo = newIndexTable[fileName]
            if oldInfo and newInfo then
                if oldInfo[XFileInfoSizeIndex] ~= newInfo[XFileInfoSizeIndex] then
                    deleteCache[fileName] = true
                    XLaunchDlcManager.WriteDownloadCache(fileName, false, true, true)
                    totalCount = totalCount + 1
                end
            elseif not newInfo then
                deleteCache[fileName] = true
                XLaunchDlcManager.WriteDownloadCache(fileName, false, true, true)
                totalCount = totalCount + 1
            end
        end
    end

    if totalCount <= 0 then
        self:OnFinish()
        return
    end

    local deleter = CsXFileDelete()
    deleter:SetRootPath(self.ModuleUpdateInfo:GetDocumentFilePathWithResType())
    -- local str = ""
    for fileName, _ in pairs(deleteCache) do
        deleter:AddTask(fileName)
        -- str = str .. fileName .. "\n"
    end
    -- CsLog.Debug(StringFormat("[XModuleUpdateStateClearFiles] deleteCache:\n%s", str))
    deleter:Start(4)

    CsGameEventManager.Instance:Notify(CsEventId.EVENT_LAUNCH_START_DOWNLOAD, totalCount, false, CsApplication.GetText("Verifying"))
    self.UpdateManager:UpdateProgress(0)
    CsTool.WaitCoroutinePerFrame(deleter, function(isComplete)
        if isComplete then
            if deleter.HasError then
                CsLog.Error(StringFormat("[XModuleUpdateStateClearFiles] file deleter error:%s", deleter.ErrorInfo))
            end

            self.UpdateManager:UpdateProgress(1)
            deleter:Clear()
            self:OnFinish()
        else
            self.UpdateManager:UpdateProgress(MathMin(1, deleter.Progress))
        end
    end)
end

return XModuleUpdateStateClearFiles
