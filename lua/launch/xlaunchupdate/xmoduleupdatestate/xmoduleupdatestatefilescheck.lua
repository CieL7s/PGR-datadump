----------------------------------------------------------------------------------------------------
-- XModuleUpdateStateFilesCheck.lua
-- description: 模块更新 - 文件检查
-- Created by liang qian
-- --------------------------------------------------------------------------------------------------

local XModuleUpdateStateBase = require("XLaunchUpdate/XModuleUpdateState/XModuleUpdateStateBase")

local CsTool = CS.XTool
local CsApplication = CS.XApplication
local CsGameEventManager = CS.XGameEventManager
local CsEventId = CS.XEventId
local CsLog = CS.XLog
local CsTime = CS.UnityEngine.Time
local CsFileVerifier = CS.XHaruDownloader.XFileVerifier
local StringFormat = string.format
local MathMin = math.min
local Pairs = pairs
local ToString = tostring

local VERIFY_THREAD_COUNT = 7
-- 中断后等待 worker 退出的时间上限（秒）：worker 在任务边界/读块边界退出，正常远小于该值
local ABORT_WAIT_TIME = 3

---@class XModuleUpdateStateFilesCheck : XModuleUpdateStateBase
local XModuleUpdateStateFilesCheck = XLaunchConst.CreateMetaTable("XModuleUpdateStateFilesCheck", XModuleUpdateStateBase)

---@override XModuleUpdateStateBase.OnEnter
function XModuleUpdateStateFilesCheck:OnEnter()
    local XFileInfoSha1Index = XLaunchConst.XFileInfoSha1Index
    local XFileInfoSizeIndex = XLaunchConst.XFileInfoSizeIndex
    local indexTable = self.UpdateManager:GetUpdateCheckTable()
    if not indexTable then
        self:OnFinish()
        return
    end

    local allDlcAsset = self.UpdateManager.ResAssetTable
    local verifier = CsFileVerifier()
    local totalCount = 0
    -- local documentDir = self.ModuleUpdateInfo:GetDocumentFilePathWithResType()

    local checkFunc
    if self.UpdateManager:IsRepairFix() then
        checkFunc = function (fileName, size, sha1)
            verifier:AddTask(fileName, size, sha1)
        end
    else
        checkFunc = function (fileName, size, sha1)
            verifier:AddTask(fileName, size)--, sha1)
        end
    end
    for fileName, info in Pairs(indexTable) do
        local sha1 = info[XFileInfoSha1Index]
        local dlcNeedDownload = allDlcAsset[fileName]
        local needCheck = not self.UpdateManager:IsInnerResource(fileName, sha1) and (dlcNeedDownload == nil or dlcNeedDownload)
        if needCheck then
            local size = info[XFileInfoSizeIndex]
            checkFunc(fileName, size, sha1)
            totalCount = totalCount + 1
        end
    end

    if totalCount <= 0 then
        verifier:Clear()
        self:OnFinish()
        return
    end

    if self.UpdateManager:IsRepairFix() then
        verifier:SetRootDirectory(self.ModuleUpdateInfo:GetDocumentFilePathWithResType())
    else
        verifier:SetRootDirectory(self.ModuleUpdateInfo:GetDownloadAbFilePath())
    end
    CsGameEventManager.Instance:Notify(CsEventId.EVENT_LAUNCH_START_DOWNLOAD, totalCount, false, CsApplication.GetText("Verifying"))
    self.UpdateManager:UpdateProgress(0, totalCount)
    verifier:Start(VERIFY_THREAD_COUNT)

    -- 中断收尾标记放在闭包里：状态对象会被复用，self._isAbort 在 OnEnterWithCheck 里会被清零，
    -- 上一轮残留的协程回调会因此误判成“没中断”，继续刷新进度甚至覆盖新一轮的 MarkFileMap。
    local isAbortPending = false -- 已请求停止，等待 worker 退出
    local isFinished = false     -- 本轮已收尾，后续帧直接忽略
    local abortTime = 0

    CsTool.WaitCoroutinePerFrame(verifier, function(isComplete)
        -- 修复弹窗点【取消】：先请求停止校验，worker 退出后才能 Clear
        if not isAbortPending and self.UpdateManager:IsAborted() then
            isAbortPending = true
            abortTime = CsTime.realtimeSinceStartup
            verifier:Stop()
        end

        if isAbortPending then
            if isFinished then return end

            -- worker 还在读文件时 Clear 会报 "Can not clear verifier while workers are running"，
            -- 这里只轮询 IsRunning，等 worker 全部退出后再收尾
            if verifier.IsRunning then
                if CsTime.realtimeSinceStartup - abortTime < ABORT_WAIT_TIME then
                    return
                end
                -- 兜底：worker 卡在极慢的磁盘/网络 IO 上，放弃该 verifier（worker 退出后由 GC 回收），
                -- 不能让整个更新流程卡死在中断上
                CsLog.Warning("[FilesCheck] abort wait worker timeout, skip clear verifier")
                isFinished = true
                self:OnAbort()
                return
            end

            isFinished = true
            verifier:Clear()
            self:OnAbort()
            return
        end

        if isComplete then
            if verifier.HasError then
                CsLog.Error(StringFormat("[FilesCheck] file verifier error:%s", ToString(verifier.ErrorInfo)))
            else
                local invalidFileNames = verifier:GetInvalidFileNames()
                local map = {}
                for i = 0, invalidFileNames.Length - 1 do
                    local fileName = invalidFileNames[i]
                    map[fileName] = true
                end
                self.UpdateManager:SetMarkFileMap(map)
            end

            self.UpdateManager:UpdateProgress(1, totalCount)
            verifier:Clear()
            self:OnFinish()
        else
            self.UpdateManager:UpdateProgress(MathMin(1, verifier.Progress), totalCount)
        end
    end)
end

return XModuleUpdateStateFilesCheck
