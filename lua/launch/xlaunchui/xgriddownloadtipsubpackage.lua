---@class XGridDownloadTipSubpackage
local XGridDownloadTipSubpackage = {}

function XGridDownloadTipSubpackage.New(gameObj, parentProxy)
    local class = {}
    setmetatable(class, { __index = XGridDownloadTipSubpackage })

    class._ClickLock = false
    class.GameObject = gameObj
    class.Parent = parentProxy
    class.XUiButton = gameObj:GetComponent(typeof(CS.XUiComponent.XUiButton))
    class.XUiButton.CallBack = function()
        class:OnBtnClick()
    end

    return class
end

function XGridDownloadTipSubpackage:RegisterClickCb(cb)
    self.Cb = cb
end

function XGridDownloadTipSubpackage:Init(data)
    self:Refresh(data)
end

function XGridDownloadTipSubpackage:Refresh(data)
    -- 勾选状态唯一权威存在数据源data.DownFlag上，格子只负责表现；
    -- 格子滚动回收/重建后从数据源恢复，状态不丢
    if data and data ~= self.Data then
        self.Data = data
        if data.DownFlag == nil then
            data.DownFlag = true -- 默认勾选下载
        end
        self.XUiButton:SetNameByGroup(1, data.Desc)
        self.XUiButton:SetNameByGroup(0, data.Name)
    end

    self:RefreshButtonState()
    self:RefreshSize()
end

function XGridDownloadTipSubpackage:RefreshSize()
    local num, unit = self:GetSizeAndUnit(self.Parent:GetToggleSize(self.Data))
    self.TotalNum = num
    self.BaseUnit = unit

    local descBase = string.format("<b>%0.2f%s</b>", self.TotalNum, self.BaseUnit)
    self.XUiButton:SetNameByGroup(2, descBase)
end

function XGridDownloadTipSubpackage:GetSizeAndUnit(size)
    local unit = "KB"
    local num = size / 1024
    if (num > 100) then
        unit = "MB"
        num = num / 1024
    end
    return num,unit
end

function XGridDownloadTipSubpackage:OnBtnClick()
    if self._ClickLock then 
        self.XUiButton:SetButtonState(CS.UiButtonState.Normal)
        return 
    end

    -- 翻转数据源勾选状态后刷新表现
    self.Data.DownFlag = not self.Data.DownFlag
    self:RefreshWithCb()
end

function XGridDownloadTipSubpackage:RefreshWithCb()
    self:RefreshButtonState()
    if self.Cb then self.Cb() end
end

function XGridDownloadTipSubpackage:RefreshButtonState()
    if self.Data.DownFlag then
        self.XUiButton:SetButtonState(CS.UiButtonState.Select)
    else
        self.XUiButton:SetButtonState(CS.UiButtonState.Normal)
    end
end

function XGridDownloadTipSubpackage:SetClickLock(flag)
    self._ClickLock = flag
end

return XGridDownloadTipSubpackage
