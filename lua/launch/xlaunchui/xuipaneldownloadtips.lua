

---@class XUiPanelDownloadTips
---@field LaunchDlcManager XLaunchDlcManager
local XUiPanelDownloadTips = {}

function XUiPanelDownloadTips.New(gameObj, parentProxy)
    local class = {}
    setmetatable(class, { __index = XUiPanelDownloadTips })
    class:Init(gameObj, parentProxy)
    return class
end

function XUiPanelDownloadTips:Init(gameObj, parentProxy)
    self.GameObject = gameObj
    self.Parent = parentProxy
    self.LaunchDlcManager = require("XLaunchDlcManager")
    self._RemoveSizeCache = nil -- 剔除大小增量缓存：nil表示失效，下次计算走全量重算
    self._RemovedSetCache = nil -- 与_RemoveSizeCache对应的勾掉resId集合
    self:InitDynamicTable()
    self:RefreshDynamicTable()
end

function XUiPanelDownloadTips:InitDynamicTable()
    local XGridDownloadTipSubpackage = require("XLaunchUi/XGridDownloadTipSubpackage")
    local XDynamicTableNormal = require("XLaunchUi/XDynamicTableNormalLaunch")
    self.DynamicTable = XDynamicTableNormal.New(self.Parent.SubpackageList)
    self.DynamicTable:SetProxy(XGridDownloadTipSubpackage, self)
    self.DynamicTable:SetDelegate(self)
end

function XUiPanelDownloadTips:SetAllGridDownloadFlag(flag)
    -- 勾选状态以数据源为唯一权威，实例化格子只刷新表现
    for i, data in ipairs(self.DynamicTable.DataSource) do
        data.DownFlag = flag
    end
    -- 批量切换一次性改变多个resId状态，增量缓存失效，首个格子回调触发一次全量重算
    self._RemoveSizeCache = nil
    self._RemovedSetCache = nil
    for k, grid in pairs(self.DynamicTable:GetGrids()) do
        grid:RefreshWithCb()
    end
end

function XUiPanelDownloadTips:SetAllGridClickLock(flag)
    for k, grid in pairs(self.DynamicTable:GetGrids()) do
        grid:SetClickLock(flag)
    end
end

function XUiPanelDownloadTips:GetRemoveList()
    local res = {}
    local subIdMap = {}
    local resMap = {}
    -- 遍历数据源而不是GetGrids()：动态列表滚动回收后格子已销毁，勾选状态存在data.DownFlag上
    -- resId可能同时属于多个可剔除分组(grid)，必须按resId去重，
    -- 与实际端GetRemoveResIdsRecord(字典解析自动去重)口径保持一致，否则显示端会重复计数
    for _, data in ipairs(self.DynamicTable.DataSource) do
        if data.DownFlag == false then
            local resIdlist = data.ResIdList
            for j = 1, #resIdlist do
                local resId = resIdlist[j]
                if not resMap[resId] then
                    resMap[resId] = true
                    table.insert(res, resId)
                end
            end
            local subId = data.SubId
            if not subIdMap[subId] then
                subIdMap[subId] = true
            end
        end
    end
    return res, subIdMap
end

-- 构建当前被勾掉剔除的resId集合(多grid共享resId时按OR语义天然去重)
function XUiPanelDownloadTips:BuildRemovedSet(toggledData)
    local removedSet = {}
    for i, data in ipairs(self.DynamicTable.DataSource) do
        local isRemoved = data.DownFlag == false
        if data == toggledData then
            isRemoved = not isRemoved
        end
        if isRemoved then
            local resIdlist = data.ResIdList
            for j = 1, #resIdlist do
                removedSet[resIdlist[j]] = true
            end
        end
    end
    return removedSet
end

-- 子包行显示当前选择下切换该行时，实际下载总量的变化。
-- 共享文件只在最后一个引用它的子包切换时计入。
---@param data table 子包行数据
---@return number 切换该行引起的下载量变化绝对值
function XUiPanelDownloadTips:GetToggleSize(data)
    if not next(self.LaunchDlcManager.GetResSizeDic()) then
        return 0
    end
    if self._RemoveSizeCache == nil then
        self:GetRemoveSize()
    end
    local toggled = {}
    for _, resId in ipairs(data.ResIdList) do
        toggled[resId] = true
    end
    local newSet = self:BuildRemovedSet(data)
    local delta = self.LaunchDlcManager.CalculateRemoveSizeDelta(toggled, self._RemovedSetCache, newSet)
    return delta < 0 and -delta or delta
end

function XUiPanelDownloadTips:_RefreshGridSizes()
    for _, grid in pairs(self.DynamicTable:GetGrids()) do
        grid:RefreshSize()
    end
end

function XUiPanelDownloadTips:GetRemoveSize()
    -- 全量精确计算并写缓存：首次点击/批量切换(全选/取消)后调用；
    -- 按"勾掉集合"精确计算：文件仅当其所有归属resId都被勾掉时才计入(与实际端true优先/OR语义一致)，
    -- 避免共享文件(属于被勾掉分组和保留分组)在显示端被重复/错误计入
    local removedSet = self:BuildRemovedSet()
    local size = self.LaunchDlcManager.CalculateRemoveSize(removedSet)
    self._RemovedSetCache = removedSet
    self._RemoveSizeCache = size
    return size
end

-- 点击单个格子翻转勾选后的增量计算：只重算本次翻转resId涉及的文件，其余复用缓存，
-- 复杂度从O(全部可剔除文件数)降为O(本次翻转涉及文件数x平均归属resId数)
---@param data table 被点击格子的数据源条目(其DownFlag已翻转)
---@return number 翻转后的剔除总大小
function XUiPanelDownloadTips:GetRemoveSizeAfterToggle(data)
    if self._RemoveSizeCache == nil then
        -- 批量切换后缓存已失效且所有格子状态已先更新，直接全量重算一次
        local size = self:GetRemoveSize()
        self:_RefreshGridSizes()
        return size
    end
    local toggled = {}
    for i, resId in ipairs(data.ResIdList) do
        toggled[resId] = true
    end
    local newSet = self:BuildRemovedSet()
    local delta = self.LaunchDlcManager.CalculateRemoveSizeDelta(toggled, self._RemovedSetCache, newSet)
    self._RemoveSizeCache = self._RemoveSizeCache + delta
    self._RemovedSetCache = newSet
    self:_RefreshGridSizes()
    return self._RemoveSizeCache
end

function XUiPanelDownloadTips:RegisterGridClickCb(cb)
    self.GridClickCb = cb
end

function XUiPanelDownloadTips:RefreshDynamicTable()
    local t = {}

    local subPackageMap = {}
    local subPackageStorage = CS.XLaunchManager.SubPackageTab
    if subPackageStorage == nil then
        error("SubPackageTab is nil")
        return
    end
    local spPairs = subPackageStorage.keyValuePairs
    for i = 0, spPairs.Length - 1 do
        local kv = spPairs[i]
        subPackageMap[kv.Key] = kv.Value
    end

    -- 遍历 LaunchRemoveSelectSubPackageIds 的所有键值对
    local storage = CS.XLaunchManager.LaunchRemoveSelectSubPackageIds
    if storage == nil then
        error("LaunchRemoveSelectSubPackageIds is nil")
        return
    end

    -- keyValuePairs 是 List<KeyValueData>
    local kPairs = storage.keyValuePairs
    for i = 0, kPairs.Length - 1 do
        local kv = kPairs[i]
        local k = kv.Key
        local subpackageIdStr = kv.Value

        -- 通过 XBuiltinText 解析真实key
        local realKey = CS.XApplication.GetText(k)
        local name, desc = string.match(realKey or "", "([^|]+)|([^|]+)")
        if not name or not desc then
            print("XUiPanelDownloadTips: invalid text, key = " .. tostring(k))
            name = tostring(k)
            desc = ""
        end

        local combinedResIds = {}
        local foundAny = false
        local subIdCache = 0
        for subId in string.gmatch(tostring(subpackageIdStr), "[^|]+") do
            local resIdsStr = subPackageMap[subId]
            if resIdsStr then
                self.LaunchDlcManager.SplitResIds(resIdsStr, false, combinedResIds, ",")
                foundAny = true
                subIdCache = subId
            else
                print("XUiPanelDownloadTips:RefreshDynamicTable subpackageId not found: " .. tostring(subId))
            end
        end

        if foundAny then
            table.insert(t, {
                SubId = subIdCache,
                Name = name,
                Desc = desc,
                ResIdList = combinedResIds,
                DownFlag = true, -- 默认勾选下载，后续勾选状态以这里为准（格子回收后不丢状态）
            })
        end
    end

    self.DynamicTable:SetDataSource(t)
    self.DynamicTable:ReloadDataSync()
    -- 数据源重建后所有DownFlag重置为true，增量缓存失效
    self._RemoveSizeCache = nil
    self._RemovedSetCache = nil
end

function XUiPanelDownloadTips:OnDynamicTableEvent(event, index, grid)
    if event == self.DynamicTable.DYNAMIC_DELEGATE_EVENT.DYNAMIC_GRID_INIT then
        local data = self.DynamicTable.DataSource[index]
        grid:Init(data)
        grid:RegisterClickCb(function ()
            if self.GridClickCb then
                -- 用grid.Data而非INIT时的data：格子点击翻转的是其当前绑定的数据
                self.GridClickCb(self:GetRemoveSizeAfterToggle(grid.Data))
            end
        end)
    elseif event == self.DynamicTable.DYNAMIC_DELEGATE_EVENT.DYNAMIC_GRID_ATINDEX then
        grid:Refresh(self.DynamicTable.DataSource[index])
    end
end

function XUiPanelDownloadTips:SetActiveEx(flag)
    self.GameObject:SetActiveEx(flag)
    if flag then
        -- 每次显示时缓存失效：若重新进入选择流程，底层文件表可能已重建，旧缓存不可信
        self._RemoveSizeCache = nil
        self._RemovedSetCache = nil
        self:_RefreshGridSizes()
    end
end

function XUiPanelDownloadTips:OnDestroy()
    if self.DynamicTable then
        self.DynamicTable:Clear()
        self.DynamicTable = nil
    end
    self.GridClickCb = nil
    self.Parent = nil
    self._RemoveSizeCache = nil
    self._RemovedSetCache = nil
end

return XUiPanelDownloadTips
