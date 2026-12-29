----------------------------------------------------------------------------------------------------
-- XModuleUpdateStateBase.lua
-- description: 模块更新状态基类
-- Created by liang qian
-- --------------------------------------------------------------------------------------------------

---@class XModuleUpdateStateBase
---@field UpdateManager XModuleUpdateManager
---@field ModuleUpdateInfo XModuleUpdateInfo
---@field _isFinish boolean
local XModuleUpdateStateBase = XLaunchConst.CreateMetaTable("XModuleUpdateStateBase")

--- 构造接口
---@param updateManager XModuleUpdateManager
function XModuleUpdateStateBase:Ctor(updateManager)
    self._isFinish = false
    self.UpdateManager = updateManager
    self.ModuleUpdateInfo = updateManager.ModuleUpdateInfo
    self:Init()
end

-- 初始化
function XModuleUpdateStateBase:Init()
end

function XModuleUpdateStateBase:OnEnterWithCheck()
    self._isAbort = false
    self._isFinish = false
    if self:IsEnter() then
        self:OnEnter()
    else
        self:OnFinish()
    end
end

--- 判断是否进入状态 默认返回true
--- @return boolean
function XModuleUpdateStateBase:IsEnter()
    return true
end

-- 进入状态
function XModuleUpdateStateBase:OnEnter()
end

-- 退出状态
function XModuleUpdateStateBase:OnExit()
end

-- 内部调用完成状态
function XModuleUpdateStateBase:OnFinish()
    if self._isAbort then return end
    if self._isFinish then return end
    self._isFinish = true
    self.UpdateManager:NextState()
end

-- 内部调用终止状态、直接完成
function XModuleUpdateStateBase:OnAbort()
    self._isAbort = true
    self.UpdateManager:FinishTask(true)
end

-- 一次输出本轮需要下载的 AB 和 Patch 文件
---@param totalSize number
function XModuleUpdateStateBase:_LogDownloadFileList()
    local CsLog = CS.XLog
    local StringFormat = string.format
    local TableConcat = table.concat
    local TableSort = table.sort
    local XFileInfoSizeIndex = XLaunchConst.XFileInfoSizeIndex

    local totalSize = self.UpdateManager:GetTotalDownloadSize()
    local abMap = self.UpdateManager:GetDownloadABMap()
    local patchMap = self.UpdateManager:GetDownloadPatchMap()
    local abNames, patchNames = {}, {}

    for fileName in pairs(abMap) do
        abNames[#abNames + 1] = fileName
    end
    for fileName in pairs(patchMap) do
        patchNames[#patchNames + 1] = fileName
    end

    TableSort(abNames)
    TableSort(patchNames)

    local lines = {
        StringFormat("[XModuleUpdateStateDownloadStartTips] totalSize:%s abCount:%d patchCount:%d",
            XLaunchConst.GetSizeText(totalSize), #abNames, #patchNames)
    }
    for i = 1, #abNames do
        local fileName = abNames[i]
        lines[#lines + 1] = StringFormat("AB: %s %s", fileName,
            XLaunchConst.GetSizeText(abMap[fileName][XFileInfoSizeIndex]))
    end
    for i = 1, #patchNames do
        local fileName = patchNames[i]
        lines[#lines + 1] = StringFormat("Patch: %s.patch %s", fileName,
            XLaunchConst.GetSizeText(patchMap[fileName].Size))
    end

    CsLog.Debug(TableConcat(lines, "\n"))
end

return XModuleUpdateStateBase
