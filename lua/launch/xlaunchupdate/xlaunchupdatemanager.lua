----------------------------------------------------------------------------------------------------
-- XLaunchUpdateManager.lua
-- description: 更新流程
-- Created by liang qian
-- --------------------------------------------------------------------------------------------------

require("XLaunchUpdate/XLaunchUpdatePlatform")

local CsApplication = CS.XApplication
local CsRemoteConfig = CS.XRemoteConfig
local CsInfo = CS.XInfo
local CsLog = CS.XLog
local CsTool = CS.XTool
local CsStringEx = CS.XStringEx
local IO = CS.System.IO
local CsFile = IO.File
local PlayerPrefs = CS.Haru.Sqlite.Storage.PlayerPrefs

local MAX_VERSION_FILE_RETRY_COUNT = 3

---@class XLaunchUpdateManager
---@field NeedLaunchTest boolean 是否需要启动测试
---@field IsReloaded boolean 是否是重新加载
---@field IsEditorOrStandalone boolean 是否是编辑器或Standalone
---@field ProcessFuncList function[] 流程函数列表
---@field ProcessFuncIndex number 当前流程索引
local XLaunchUpdateManager = XLaunchConst.CreateMetaTable("XLaunchUpdateManager")

-- 初始化
function XLaunchUpdateManager:Ctor()
    self.LaunchSelectType = CS.XRemoteConfig.LaunchSelectType or 0
    self.IsUpdateVersion2 = true
    self.NeedLaunchTest = CS.XResourceManager.NeedLaunchTest
    local info = XLaunchUpdatePlatform.GetPlatformInfo()
    self.IsEditorOrStandalone = info.IsEditorOrStandalone
    -- 更新流程
    local appVersion = CsInfo.Version
    if not XLaunchConst.ForceUpdate then
        self._IsSkipUpdate = appVersion == CsRemoteConfig.DocumentVersion and appVersion == CsRemoteConfig.LaunchModuleVersion
    else
        self._IsSkipUpdate = false
    end
    CsLog.Debug(string.format("appVersion:%s, DocumentVersion:%s, LaunchModuleVersion:%s IsSkipUpdate:%s", 
        appVersion, CsRemoteConfig.DocumentVersion, CsRemoteConfig.LaunchModuleVersion, self._IsSkipUpdate))

    self._DocFilePath = info.DocumentFilePath
    self._VersionPath = string.format("%s/ver", self._DocFilePath)
    self._Client2CdnPath = string.format("%s/client2cdn", self._DocFilePath)
    CS.XResourceManager.VersionInfoPath = self._VersionPath
    CS.XResourceManager.Client2CdnPath = self._Client2CdnPath
    if CS.XApplication.Debug then
        local time = os.time()
        self._VersionUrl = string.format("%s/LastBuildVersion.json?%s", info.DocumentUrl, time)
        self._Client2CdnUrl = string.format("%s/Client2Cdn.json?%s", info.DocumentUrl, time)
    else
        self._VersionUrl = string.format("%s/LastBuildVersion.json", info.DocumentUrl)
        self._Client2CdnUrl = string.format("%s/Client2Cdn.json", info.DocumentUrl)
    end

    self._NextFunc = function(...) self:NextTask(...) end

    self._WarmUpShaderCallback = function(eventName, params)
        local isSkip = false
        if params.Length > 0 then
            isSkip = params[0]
        end
        self:DoShaderWarmUp(isSkip)
    end
    CS.XGameEventManager.Instance:RegisterEvent(XLaunchConst.EVENT_SHADER_WARM_UP, self._WarmUpShaderCallback)
end

-- region 模块流程

-- 检查更新更新入口 Main
function XLaunchUpdateManager:CheckUpdate(isReloaded)
    self.IsReloaded = isReloaded or false
    -- 检测App更新
    if XLaunchConst.CheckAppUpdate() then
        -- Pc模式
        if CS.XUiPc.XUiPcManager.IsPcMode() then
            -- 云游戏
            if CS.XInfo.IsCloudGame then 
                -- 退出
                CS.XWLinkAgent.Exit(CsApplication.GetText("CloudGameUpdateApplication"))
            else
                -- 提示更新，退出应用
                CsTool.WaitCoroutine(
                    CsApplication.CoDialog(
                        CsApplication.GetText("Tip"),
                        CsStringEx.Format(CsApplication.GetText("PCUpdateApplication"),
                        CsInfo.Version),
                    nil, 
                    CsApplication.Exit)
                )
            end
        else
            -- 提示更新，下载更新
            local apkDownloadManager = require("XLaunchUpdate/XApkDownloadManager")
            apkDownloadManager.Init()
            apkDownloadManager.Execute()
        end
    else
        -- 无需更新App，并删除本地下载的Apk（更新后重启的清理）
        if XLaunchConst.CheckDownloadChannel() then
            local apkSavePath = XLaunchConst.GetApkSavePath()
            if CsFile.Exists(apkSavePath) then
                CsLog.Debug("[Apk] - Clean Apk path:" .. apkSavePath)
                CS.XFileTool.DeleteFile(apkSavePath)
            end
        end

        -- 更新流程
        self:StartUpdateLoop()
    end
end

-- 开始更新流程
function XLaunchUpdateManager:StartUpdateLoop()
    -- CS.XGameEventManager.Instance:Notify(CS.XEventId.EVENT_LAUNCH_START_LOADING)
    -- 编辑器模式只需要直接进入，不需要走ab数据
    if CS.UnityEngine.Application.platform == CS.UnityEngine.RuntimePlatform.WindowsEditor and not self.NeedLaunchTest then
        self.ProcessFuncList = {
            self.UpdateMatrixModule,                -- 更新游戏模块
            self.InitGame,                          -- 初始化游戏
        }
    else
        -- 更新流程列表
        self.ProcessFuncList = {
            self.StartTask,                         -- 启动任务
            self.UnzipLocalFile,                    -- Debug包解压本地压缩包
            self.InitClient2Cdn,                    -- 下载Client2Cdn(开发态跳过, 审核模式需要)
            self.RemoteVersionFile,                 -- 下载版本文件(开发态跳过)
            self.TestDebugModule,                   -- 测试Debug模块
            self.UpdateLaunchModule,                -- 更新启动模块
            -- ****** 以下内容才能进行更新 ******
            self.PreloadMaxtrixModule,              -- 预加载游戏模块
            self.PreUpdateMatrixModule,             -- 更新前的临时版本清理
            self.UpdateMatrixModule,                -- 更新游戏模块
            self.InjectFixEngineInit,               -- 注入修复引擎初始化
            self.ShaderWarmUpTask,                  -- 预热Shader
            self.InitGame,                          -- 初始化游戏
        }
    end
    
    self.ProcessFuncIndex = 0
    self:NextTask()
end

-- 下一个任务事件
function XLaunchUpdateManager:NextTask()
    self.ProcessFuncIndex = self.ProcessFuncIndex + 1
    local launchUpdateManagerTaskFunc = self.ProcessFuncList[self.ProcessFuncIndex]
    if launchUpdateManagerTaskFunc then
        -- 同帧直通: 纯本地任务立即执行完, 下载/对话框等异步任务在各自回调处继续,
        -- 去掉每个任务一帧的调度等待, 减少进入游戏前的空转时间
        if XLaunchConst.FrameDebug then
            -- 延迟执行
            CS.XScheduleManager.ScheduleNextFrame(function()
                launchUpdateManagerTaskFunc(self)
            end, "XLaunchUpdateManager")
        else
            launchUpdateManagerTaskFunc(self)
        end
    end
end

-- 开始任务 初始化数据
function XLaunchUpdateManager:StartTask()
    self._ProfileTimeStart = XLaunchConst.GetRunTime()
    self:NextTask()
end

-- 结束任务 清理数据
function XLaunchUpdateManager:Clear()
    collectgarbage("collect")
end

-- endregion

-- region 具体任务实现

-- 是否需要获取版本文件
function XLaunchUpdateManager:IsNeedGetVersionFile()
    return not self.IsEditorOrStandalone or CsApplication.Mode == CS.XMode.Release or self.NeedLaunchTest
end

-- 下载Client2Cdn配置文件(与版本文件下载保持独立, 模式区分):
-- 开发态(DebugMode/IsNeedGetVersionFile=false)不需要走版本更新流程, 不下载;
-- 审核模式(IsHideFunc)仍需要Client2Cdn做CDN路由, 正常下载
function XLaunchUpdateManager:InitClient2Cdn(isForce)
    if not isForce then
        if XLaunchConst.IsUpdateClose or self._IsSkipUpdate or XLaunchConst.DebugMode then
            self:NextTask()
            return
        end
        if self.IsReloaded then
            self:InitClient2CdnFile()
            return
        end
    end
    if self:IsNeedGetVersionFile() then
        local function downloadByHaru()
            XLaunchConst.StartDownloadFile(function(downloadGroup)
                downloadGroup:AddTask(self._Client2CdnUrl, self._Client2CdnPath)
            end,
            function()
                self:InitClient2CdnFile()
            end)
        end
        local startTime = XLaunchConst.GetRunTime()
        XLaunchConst.RecordFileMark("client2cdn", 1, 0, 0, 0)
        XLaunchConst.DownloadSingleFileByUriPrefixDownloader(self._Client2CdnUrl, self._Client2CdnPath,
            function()
                local costTime = XLaunchConst.GetRunTime() - startTime
                XLaunchConst.RecordFileMark("client2cdn", 1, 0, costTime, 1)
                self:InitClient2CdnFile()
            end,
            function()
                CsLog.Warning("[UriPrefix.SingleFile] Client2Cdn fallback:Haru")
                downloadByHaru()
            end, nil, nil, "Client2Cdn", true)
    else
        self:NextTask()
    end
end

-- 解析Client2Cdn文件, 失败重新下载(原重试语义)
function XLaunchUpdateManager:InitClient2CdnFile()
    local jsonDataClient2Cdn = XLaunchConst.LoadJsonFile(self._Client2CdnPath)
    if not jsonDataClient2Cdn then
        CsLog.Error("[XLaunchUpdateManager] InitClient2CdnFile jsonDataClient2Cdn is nil")
        self:InitClient2Cdn(true)
        return
    end
    XLaunchConst.Client2Cdn = jsonDataClient2Cdn
    self:NextTask()
end

-- 获取更新模块信息
function XLaunchUpdateManager:UseUpdateModule(resFileType)
    local XModuleUpdateManager = require("XLaunchUpdate/XModuleUpdateManager")
    local updateModuleManager = XModuleUpdateManager.New()
    updateModuleManager:Init(resFileType, self._NextFunc, self.IsReloaded)
    updateModuleManager:Execute(self.IsReloaded)
end

-- 压缩模块检测
function XLaunchUpdateManager:UnzipLocalFile()
    -- if not CsRemoteConfig.Debug then
    --     self:NextTask()
    --     return
    -- end
    local XLaunchLocalZipUnzip = require("XLaunchUpdate/XLaunchLocalZipUnzip")
    XLaunchLocalZipUnzip.Run(self._NextFunc)
end

-- 初始化版本文件
function XLaunchUpdateManager:InitVersionFile()
    local jsonData = XLaunchConst.LoadJsonFile(self._VersionPath)
    local needUpdateAgain = false
    if not jsonData then
        CsLog.Error("[XLaunchUpdateManager] InitVersionFile jsonData is nil")
        needUpdateAgain = true
    end
    if needUpdateAgain then
        self:RemoteVersionFile(true)
        return
    end

    for key, value in pairs(jsonData) do
        XLaunchConst[key] = value
    end

    self:NextTask()
end

-- 下载版本文件(LastBuildVersion): 开发态(DebugMode)与审核模式(IsHideFunc)不走版本更新, 跳过
function XLaunchUpdateManager:RemoteVersionFile(isForce)
    if not isForce then
        if XLaunchConst.IsUpdateClose or self._IsSkipUpdate or XLaunchConst.DebugMode then
            self:NextTask()
            return
        end
        if self.IsReloaded then
            self:InitVersionFile()
            return
        end
    end

    if self:IsNeedGetVersionFile() then
        if not self._DownloadTimes then
            self._DownloadTimes = 1
            self._RetryDownloadRemoteVersionFunc = function()
                self._DownloadTimes = 0
                self:RemoteVersionFile(true)
            end
        else
            self._DownloadTimes = self._DownloadTimes + 1
        end
        if self._DownloadTimes > MAX_VERSION_FILE_RETRY_COUNT then
            XLaunchConst.ShowStartErrorDialog("FileManagerInitFileTableDownloadError", 
                self._RetryDownloadRemoteVersionFunc,
                self._RetryDownloadRemoteVersionFunc,
                CsApplication.GetText("Retry"))
            return
        end
        local startTime = XLaunchConst.GetRunTime()
        XLaunchConst.RecordFileMark("version_file", 1, 0, 0, 0)

        local finishCbFunc = function()
            XLaunchConst.RecordFileMark("version_file", 1, 1, XLaunchConst.GetRunTime() - startTime, 1)
            self:InitVersionFile()
        end

        local function downloadByHaru()
            XLaunchConst.StartDownloadFile(function(downloadGroup)
                downloadGroup:AddTask(self._VersionUrl, self._VersionPath)
            end,
            finishCbFunc)
        end

        XLaunchConst.DownloadSingleFileByUriPrefixDownloader(self._VersionUrl, self._VersionPath,
            finishCbFunc,
            function()
                CsLog.Warning("[UriPrefix.SingleFile] LastBuildVersion fallback:Haru")
                downloadByHaru()
            end, nil, nil, "LastBuildVersion", true)
    else
        self:NextTask()
    end
end

function XLaunchUpdateManager:TestDebugModule()
    if not XLaunchConst.DebugMode then
        self:NextTask()
        return
    end
    self._VersionPath = string.format("%s/LastBuildVersion.json", self._DocFilePath)
    if XLaunchConst.FileExists(self._VersionPath) then
        local jsonData = XLaunchConst.LoadJsonFile(self._VersionPath)
        if jsonData then
            for key, value in pairs(jsonData) do
                XLaunchConst[key] = value
            end
        end
        CS.XResourceManager.VersionInfoPath = self._VersionPath
    end
    self._Client2CdnPath = string.format("%s/Client2Cdn.json", self._DocFilePath)
    if XLaunchConst.FileExists(self._Client2CdnPath) then
        local jsonDataClient2Cdn = XLaunchConst.LoadJsonFile(self._Client2CdnPath)
        if jsonDataClient2Cdn then
            XLaunchConst.Client2Cdn = jsonDataClient2Cdn
        end
        CS.XResourceManager.Client2CdnPath = self._Client2CdnPath
    end
    self:NextTask()
end

-- 更新LaunchModule
function XLaunchUpdateManager:UpdateLaunchModule()
    if self:IsNeedGetVersionFile() and not self.IsReloaded then
        self:UseUpdateModule(RES_FILE_TYPE.LAUNCH_MODULE)
    else
        self:NextTask()
    end
end

-- 预下载
function XLaunchUpdateManager:PreloadMaxtrixModule()
    if CsRemoteConfig.PreloadEnable == 1 then
        local XModuleUpdateManager = require("XLaunchUpdate/XModuleUpdateManager")
        local downloadManager = XModuleUpdateManager.New()
        downloadManager:Init(RES_FILE_TYPE.MATRIX_FILE, self._NextFunc)
        downloadManager:ExecuteMergePredownload()
    else
        self:NextTask()
    end
end

-- 清除更新的临时版本内容
function XLaunchUpdateManager:PreUpdateMatrixModule()
    -- 新数据补充兼容代码，7.1后面去掉这块逻辑
    if not XLaunchConst.UpdatePatchedList then
        local jsonData = XLaunchConst.LoadJsonFile(self._VersionPath)
        if jsonData then
            XLaunchConst.UpdatePatchedList = jsonData.UpdatePatchedList
        end
    end
    if self:IsNeedGetVersionFile() then
        local XModuleUpdateManager = require("XLaunchUpdate/XModuleUpdateManager")
        local downloadManager = XModuleUpdateManager.New()
        downloadManager:Init(RES_FILE_TYPE.MATRIX_FILE, self._NextFunc)
        downloadManager:ExecuteTempFile()
    else
        self:NextTask()
    end
end

-- 启动注入修复引擎初始化
function XLaunchUpdateManager:InjectFixEngineInit()
    local injectfixInitFunc = CS.XGame.InjectFixEngineInit
    if injectfixInitFunc then injectfixInitFunc() end
    self:NextTask()
end

-- 更新MatrixModule
function XLaunchUpdateManager:UpdateMatrixModule()
    if self:IsNeedGetVersionFile() then
        CsLog.Debug("Release 模式运行")
        self:UseUpdateModule(RES_FILE_TYPE.MATRIX_FILE)
    elseif self.IsEditorOrStandalone and CsApplication.Mode == CS.XMode.Debug then
        CsLog.Debug("Debug 模式运行")
        self:NextTask()
    elseif self.IsEditorOrStandalone and CsApplication.Mode == CS.XMode.Editor then
        CsLog.Debug("Editor 模式运行")
        CS.XResourceManager.InitEditor()
        self:NextTask()
    end
end

-- 实现Shader热更
function XLaunchUpdateManager:ShaderWarmUpTask()
    CsLog.Warning(string.format("[XLaunchUpdateManager] - Task: ShaderWarmUpTask 开始预热, 更新总时长 Time: %s", XLaunchConst.GetRunTime() - self._ProfileTimeStart))
    self._UpdateTaskFinished = true
    if not self._ShaderWarmUping then
        self:DoShaderWarmUp()
    else
        if self._ShaderWarmUpTaskFinished then
            self:CheckShaderWarmUpTaskFinished()
        end
    end
end

-- Shader热更完成
function XLaunchUpdateManager:CheckShaderWarmUpTaskFinished()
    self._ShaderWarmUpTaskFinished = true
    if self._UpdateTaskFinished then
        self:NextTask()
    end
end

-- 温热Shader
function XLaunchUpdateManager:DoShaderWarmUp(isSkip)
    CsLog.Debug(string.format("[XLaunchUpdateManager]DoShaderWarmUp isSkip %s", isSkip))
    self._ShaderWarmUping = true
    if isSkip then
        self:CheckShaderWarmUpTaskFinished()
        return
    end
    local value = PlayerPrefs.GetInt(XLaunchConst.ShaderWarmUpKey, 1)
    if value == 0 or not CS.XRemoteConfig.IsShaderWarmUp or CS.XRemoteConfig.IsHideFunc then
        self:CheckShaderWarmUpTaskFinished()
        return
    end
    local xsvcInst = CS.XSVCWarmUp.Instance
    if not xsvcInst then
        self:CheckShaderWarmUpTaskFinished()
        return
    end
    local value = PlayerPrefs.GetInt(XLaunchConst.ShaderWarmUpFinishKey, 0)
    if value == 0 then
        xsvcInst:WarmUpShader()
    else
        xsvcInst:WarmUpShader(100)
    end
    local vtotalCount = xsvcInst.TotalVariantCount
    if vtotalCount <= 0 then
        self:CheckShaderWarmUpTaskFinished()
        return
    end

    CsLog.Debug("[XLaunchUpdateManager]DoShaderWarmUp start")
    local updateProgressStateFunc = function(progress)
        if not self._UpdateTaskFinished then return end
        if not self._UpdateProgressShaderState then
            self._UpdateProgressShaderState = true
            CS.XGameEventManager.Instance:Notify(CS.XEventId.EVENT_LAUNCH_START_DOWNLOAD, vtotalCount, false, CsApplication.GetText("ShaderWarmUp") .. "(%d/%d)")
        end
        CsApplication.SetProgress(progress)
    end

    local warmUpTime = XLaunchConst.GetRunTime()
    updateProgressStateFunc(0)
    local timerId
    timerId = CS.XScheduleManager.ScheduleForever(function()
        local progress = xsvcInst.WarmUpProgress
        updateProgressStateFunc(progress)
        if progress >= 1 then
            local cost = XLaunchConst.GetRunTime() - warmUpTime
            CsLog.Debug("Shader WarmUp cost time " .. cost)
            PlayerPrefs.SetInt(XLaunchConst.ShaderWarmUpKey, 0)
            PlayerPrefs.SetInt(XLaunchConst.ShaderWarmUpFinishKey, 1)
            PlayerPrefs.Save()
            CS.XScheduleManager.UnSchedule(timerId)

            local dict = {
                ["version"] = CS.XRemoteConfig.DocumentVersion,
                ["mode"] = "shader_warm_up_end",
                ["time_cost"] = cost,
            }
            CS.XRecord.Record(dict, "80040", "UpdateModuleShaderWarmUp")
            self:CheckShaderWarmUpTaskFinished()
        end
    end, 100)
end

-- 进入游戏
function XLaunchUpdateManager:InitGame()
    -- 打开类型
    local installedBuildNumber = PlayerPrefs.GetString(XLaunchConst.BuildNumberKey, "")
    local openType
    if installedBuildNumber == "" then
        openType = 1
    elseif installedBuildNumber ~= CS.XInfo.BuildNumber then
        openType = 2
    else
        openType = 0
    end
    local totalSize = XLaunchConst.GetRecordTotalDownloadSize(RES_FILE_TYPE.MATRIX_FILE, XLaunchConst.OldVersion, CS.XRemoteConfig.LeastLaunchVersion)
    local XLaunchDlcManager = require("XLaunchDlcManager")
    -- 埋点: 进入游戏时, 分包开关是否改变
    local isUpdate = XLaunchConst.GetKeyValue(XLaunchConst.IsUpdateKey) or false
    local cost = XLaunchConst.GetRunTime() - (self._ProfileTimeStart or 0)
    local dict = {
        ["open_type"] = openType,
        ["origin_version"] = XLaunchConst.OldVersion,
        ["target_version"] = CS.XRemoteConfig.LeastLaunchVersion,
        ["version"] = CS.XRemoteConfig.DocumentVersion,
        ["mode"] = isUpdate and "update_cost" or "enter_cost",
        ["time_cost"] = cost,
        ["extra"] = XLaunchDlcManager.GetInitialDownloadExtra(),
        ["download_size"] = XLaunchConst.DownloadSize,
        ["download_time"] = XLaunchConst.DownloadTime,
        ["download_speed"] = XLaunchConst.DownloadSize / XLaunchConst.DownloadTime,
        ["total_size"] = totalSize,
        ["iscloud"] = CS.XInfo.IsCloudGame and 1 or 0,
    }
    CS.XRecord.Record(dict, "80041", "UpdateModuleFlow")

    PlayerPrefs.SetString(XLaunchConst.BuildNumberKey, CS.XInfo.BuildNumber)
    CS.XResourceManager.IndexPath = nil
    CS.XGameEventManager.Instance:RemoveEvent(XLaunchConst.EVENT_SHADER_WARM_UP, self._WarmUpShaderCallback)
    CS.XGameEventManager.Instance:Notify(CS.XEventId.EVENT_LAUNCH_START_LOADING)

    -- 清空索引解析缓存, 释放更新流程占用的解码表内存
    local XUpdateDataContextClass = require("XLaunchUpdate/XUpdateDataContext")
    XUpdateDataContextClass.ClearIndexParseCache()

    -- 进入游戏后再做全量GC: 回收更新流程临时对象, 避免GC停顿阻塞在进入游戏前
    self:Clear()

    -- 启动游戏
    CS.XGame.InitGame()
end

-- endregion

return XLaunchUpdateManager.New()
