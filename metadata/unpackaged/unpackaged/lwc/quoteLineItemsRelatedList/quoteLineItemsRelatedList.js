import { LightningElement, api, wire, track } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import { refreshApex } from '@salesforce/apex';
import { registerRefreshHandler, unregisterRefreshHandler } from 'lightning/refresh';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import LightningConfirm from 'lightning/confirm';
import getQuoteLineItems from '@salesforce/apex/QuoteLineItemsController.getQuoteLineItems';
import deleteQuoteLineItems from '@salesforce/apex/QuoteLineItemsController.deleteQuoteLineItems';
import updateQuoteLineItems from '@salesforce/apex/QuoteLineItemsController.updateQuoteLineItems';
import getRevenueTypeOptions from '@salesforce/apex/QuoteLineItemsController.getRevenueTypeOptions';

const CARD_TITLE = 'Quote Line Items';
const OBJECT_QUOTE_LINE_ITEM = 'QuoteLineItem';
const OBJECT_PRODUCT = 'Product2';
const BROWSE_CATALOG_REFRESH_EVENT = 'browsecatalogrefresh';
const PAGE_SCROLLBAR_CLASS = 'quote-lines-hide-page-scrollbar';
const PAGE_SCROLLBAR_STYLE_ID = 'quote-lines-hide-page-scrollbar-style';
const APPROVAL_LOCK_TOAST_MESSAGE =
    'This quote is currently under approval review. Updates are locked until the review is complete.';
const DECIMAL_FORMATTER = new Intl.NumberFormat('en-US', {
    minimumFractionDigits: 2,
    maximumFractionDigits: 2
});
const MARGIN_FORMATTER = new Intl.NumberFormat('en-US', {
    minimumFractionDigits: 1,
    maximumFractionDigits: 1
});
const CURRENCY_FORMATTER = new Intl.NumberFormat('en-US', {
    style: 'currency',
    currency: 'USD',
    minimumFractionDigits: 2,
    maximumFractionDigits: 2
});
const AUTO_REFRESH_DELAY = 750;
const AUTO_REFRESH_MIN_INTERVAL = 3000;
const DEFAULT_REVENUE_TYPE_OPTIONS = [
    { label: 'New', value: 'New' },
    { label: 'Renewal', value: 'Renewal' },
    { label: 'Upsell', value: 'Upsell' }
];

export default class QuoteLineItemsRelatedList extends NavigationMixin(LightningElement) {
    @api recordId;
    @track rows = [];
    @track isLoading = true;
    @track error = null;
    @track bulkTermValue = null;

    expandedBundles = {};
    selectedKeys = new Set();
    wiredResult;
    dirtyById = new Map();
    editingCell = null;
    editModal = null;
    openActionMenuKey = null;
    isBrowseCatalogOpen = false;
    browseSelectedCount = 0;
    browseIsSaving = false;
    browseHasInvalidSelection = false;
    browseHasStandaloneSelection = false;
    browseHasCustomItemDraft = false;
    browseActiveCatalogTab = 'catalog';
    browseIsStandaloneReviewVisible = false;
    browseInitialBundleProductId = null;
    browseInitialBundleProductName = null;
    browseBundleProductId = null;
    browseBundleProductName = null;
    refreshHandlerId;
    revenueTypeOptions = [];
    autoRefreshTimer;
    lastAutoRefresh = 0;
    handleWindowFocusBound = this.handleWindowFocus.bind(this);
    handleVisibilityChangeBound = this.handleVisibilityChange.bind(this);
    handleDocumentFocusInBound = this.handleDocumentFocusIn.bind(this);
    handleBrowseCatalogRefreshBound = this.handleBrowseCatalogRefresh.bind(this);

    @wire(getRevenueTypeOptions)
    wiredRevenueTypes({ data }) {
        if (data && data.length) {
            this.revenueTypeOptions = data.map((option) => ({
                label: option.label,
                value: option.value
            }));
        } else {
            this.revenueTypeOptions = DEFAULT_REVENUE_TYPE_OPTIONS;
        }
    }

    connectedCallback() {
        this.refreshHandlerId = registerRefreshHandler(this, this.refreshHandler.bind(this));
        this.hidePageScrollbar();
        window.addEventListener('focus', this.handleWindowFocusBound);
        window.addEventListener(BROWSE_CATALOG_REFRESH_EVENT, this.handleBrowseCatalogRefreshBound);
        document.addEventListener('visibilitychange', this.handleVisibilityChangeBound);
        document.addEventListener('focusin', this.handleDocumentFocusInBound);
    }

    disconnectedCallback() {
        unregisterRefreshHandler(this.refreshHandlerId);
        this.restorePageScrollbar();
        window.removeEventListener('focus', this.handleWindowFocusBound);
        window.removeEventListener(BROWSE_CATALOG_REFRESH_EVENT, this.handleBrowseCatalogRefreshBound);
        document.removeEventListener('visibilitychange', this.handleVisibilityChangeBound);
        document.removeEventListener('focusin', this.handleDocumentFocusInBound);
        window.clearTimeout(this.autoRefreshTimer);
    }

    hidePageScrollbar() {
        if (!document.getElementById(PAGE_SCROLLBAR_STYLE_ID)) {
            const style = document.createElement('style');
            style.id = PAGE_SCROLLBAR_STYLE_ID;
            style.textContent = `
                html.${PAGE_SCROLLBAR_CLASS},
                body.${PAGE_SCROLLBAR_CLASS} {
                    -ms-overflow-style: none;
                    scrollbar-width: none;
                }
                html.${PAGE_SCROLLBAR_CLASS}::-webkit-scrollbar,
                body.${PAGE_SCROLLBAR_CLASS}::-webkit-scrollbar {
                    display: none;
                    height: 0;
                    width: 0;
                }
            `;
            document.head.appendChild(style);
        }

        document.documentElement.classList.add(PAGE_SCROLLBAR_CLASS);
        document.body.classList.add(PAGE_SCROLLBAR_CLASS);
    }

    restorePageScrollbar() {
        document.documentElement.classList.remove(PAGE_SCROLLBAR_CLASS);
        document.body.classList.remove(PAGE_SCROLLBAR_CLASS);
    }

    refreshHandler() {
        return this.refreshData();
    }

    handleWindowFocus() {
        this.scheduleAutoRefresh();
    }

    handleVisibilityChange() {
        if (!document.hidden) {
            this.scheduleAutoRefresh();
        }
    }

    handleDocumentFocusIn() {
        this.scheduleAutoRefresh();
    }

    handleBrowseCatalogRefresh(event) {
        const savedQuoteId = event?.detail?.recordId;
        if (savedQuoteId && savedQuoteId !== this.recordId) {
            return;
        }

        window.clearTimeout(this.autoRefreshTimer);
        this.lastAutoRefresh = Date.now();
        this.refreshData();
    }

    scheduleAutoRefresh() {
        if (this.isLoading || this.hasDirty || !this.wiredResult) {
            return;
        }

        window.clearTimeout(this.autoRefreshTimer);
        this.autoRefreshTimer = window.setTimeout(() => {
            const now = Date.now();
            if (now - this.lastAutoRefresh < AUTO_REFRESH_MIN_INTERVAL) {
                return;
            }

            this.lastAutoRefresh = now;
            this.refreshData();
        }, AUTO_REFRESH_DELAY);
    }

    async refreshData(showSpinner = false) {
        if (!this.wiredResult) {
            return;
        }

        if (showSpinner) {
            this.isLoading = true;
        }

        try {
            await refreshApex(this.wiredResult);
        } finally {
            if (showSpinner) {
                this.isLoading = false;
            }
        }
    }

    get lineCount() {
        const total = this.populatedTermCount;
        return total > 0 ? total : this.leafCount;
    }

    get groupCount() {
        return this.lineGroupRows.length;
    }

    get leafCount() {
        let count = 0;
        for (const row of this.rows) {
            count += row.isBundle ? (row.children ? row.children.length : 0) : 1;
        }
        return count;
    }

    get allSelected() {
        return this.leafCount > 0 && this.selectedKeys.size === this.leafCount;
    }

    get someSelected() {
        return this.selectedKeys.size > 0 && !this.allSelected;
    }

    get cardTitle() {
        return CARD_TITLE;
    }

    get hasData() {
        return !this.isLoading && !this.error && this.rows.length > 0;
    }

    get isEmpty() {
        return !this.isLoading && !this.error && this.rows.length === 0;
    }

    get hasSelection() {
        return this.selectedKeys.size > 0;
    }

    get populatedTermCount() {
        return this.getLeafRows(this.rows).filter((row) => row.displayContractPeriod != null).length;
    }

    get applyTermDisabled() {
        return !this.hasSelection || !this.isPositiveInteger(this.bulkTermValue);
    }

    get deleteButtonDisabled() {
        return !this.hasSelection;
    }

    get lineGroupRows() {
        return this.rows.filter((row) => row.isBundle);
    }

    get displayedRows() {
        return this.rows;
    }

    get hasBundles() {
        return this.rows.some((row) => row.isBundle);
    }

    get anyCollapsed() {
        return this.lineGroupRows.some((row) => !row.isExpanded);
    }

    get showViewAll() {
        return this.hasData && this.anyCollapsed;
    }

    get expandAllLabel() {
        return this.anyCollapsed ? 'Expand All' : 'Collapse All';
    }

    get expandAllIcon() {
        return this.anyCollapsed ? 'utility:expand_all' : 'utility:collapse_all';
    }

    get hasDirty() {
        return this.dirtyById.size > 0;
    }

    get dirtyCountText() {
        const changeCount = this.dirtyById.size;
        return `${changeCount} unsaved change${changeCount === 1 ? '' : 's'}`;
    }

    get allRowsSelected() {
        return this.leafCount > 0 && this.selectedKeys.size === this.leafCount;
    }

    get selectAllLabel() {
        return this.hasSelection ? 'Unselect' : 'Select All';
    }

    get hasEditModal() {
        return this.editModal !== null;
    }

    @wire(getQuoteLineItems, { quoteId: '$recordId' })
    wiredLineItems(result) {
        this.wiredResult = result;
        const { data, error } = result;
        this.isLoading = false;

        if (data) {
            this.error = null;
            this.rows = this.applyEditState(this.buildRows(data));
        } else if (error) {
            this.error = error;
            this.rows = [];
        }
    }

    applyEditState(rows) {
        return rows.map((row) => {
            if (row.isBundle) {
                return {
                    ...row,
                    actionMenuOpen: this.openActionMenuKey === row.key,
                    children: row.children.map((childRow) => this.enrichEditable(childRow))
                };
            }

            return this.enrichEditable(row);
        });
    }

    enrichEditable(row) {
        const dirty = this.dirtyById.get(row.key) || {};
        const editing = this.editingCell;
        const qtyDirty = 'Quantity' in dirty;
        const termDirty = 'Contract_Period__c' in dirty;
        const priceDirty = 'UnitPrice' in dirty;
        const discountDirty = 'Discount' in dirty;
        const revTypeDirty = 'Revenue_Type__c' in dirty;
        const existingQtyDirty = 'Existing_Quantity__c' in dirty;
        const existingUnitPriceDirty = 'Existing_Unit_Price__c' in dirty;
        const quantity = qtyDirty ? dirty.Quantity : row.quantity;
        const contractPeriod = termDirty ? dirty.Contract_Period__c : row.contractPeriod;
        const unitPrice = priceDirty ? dirty.UnitPrice : row.unitPrice;
        const discount = discountDirty ? dirty.Discount : row.discount;
        const revenueType = revTypeDirty ? dirty.Revenue_Type__c : row.revenueType;
        const existingQuantity = existingQtyDirty ? dirty.Existing_Quantity__c : row.existingQuantity;
        const existingUnitPrice = existingUnitPriceDirty
            ? dirty.Existing_Unit_Price__c
            : row.existingUnitPrice;
        const existingQtyDisabled = this.isNewRevenueType(revenueType);
        const hasPricingDirty = qtyDirty || termDirty || priceDirty || discountDirty;
        const subTotal = hasPricingDirty
            ? this.calculateLineSubtotal({ ...row, quantity, contractPeriod, unitPrice })
            : row.subTotal;
        const totalPrice = hasPricingDirty
            ? this.calculateLineTotal({ ...row, quantity, contractPeriod, unitPrice, discount })
            : row.totalPrice;
        const monthlyTotal = hasPricingDirty
            ? this.calculateMonthlyTotal({ totalPrice, contractPeriod })
            : row.monthlyTotal;
        const termIsMissing = contractPeriod == null;
        const termIsEditing =
            editing && editing.key === row.key && editing.field === 'Contract_Period__c';

        return {
            ...row,
            actionMenuOpen: this.openActionMenuKey === row.key,
            displayQuantity: quantity,
            displayContractPeriod: contractPeriod,
            displayContractPeriodText: contractPeriod != null ? contractPeriod : 'Enter term',
            displayListPriceText: this.formatCurrency(row.listPrice),
            displayUnitPrice: unitPrice,
            displayUnitPriceText: this.formatCurrency(unitPrice),
            displayDiscount: discount,
            displayDiscountText: this.formatDecimal(discount),
            displayExistingQuantity: existingQuantity,
            displayExistingQuantityText: existingQuantity == null ? '' : existingQuantity,
            displayExistingUnitPrice: existingUnitPrice,
            displayExistingUnitPriceText: this.formatCurrency(existingUnitPrice),
            displayExistingMrrText: this.formatCurrency(row.existingMrr),
            displayExistingTcvText: this.formatCurrency(row.existingTcv),
            displaySubTotal: subTotal,
            displaySubTotalText: this.formatCurrency(subTotal),
            displayTotalPrice: totalPrice,
            displayTotalPriceText: this.formatCurrency(totalPrice),
            displayMonthlyTotal: monthlyTotal,
            displayMonthlyTotalText: this.formatCurrency(monthlyTotal),
            displayRevenueType: revenueType === '-' ? null : revenueType,
            displayRevenueTypeText: revenueType || '-',
            displayMarginText: this.formatMargin(row.margin),
            displayMrrText: this.formatCurrency(row.mrr),
            displayNetMrrText: this.formatCurrency(row.netMrr),
            displayNetTcvText: this.formatCurrency(row.netTcv),
            qtyIsEditing: editing && editing.key === row.key && editing.field === 'Quantity',
            termIsEditing,
            showTermInput: termIsMissing || termIsEditing,
            termPlaceholder: 'Enter term',
            priceIsEditing: editing && editing.key === row.key && editing.field === 'UnitPrice',
            existingUnitPriceIsEditing:
                editing && editing.key === row.key && editing.field === 'Existing_Unit_Price__c',
            existingQtyIsEditing:
                !existingQtyDisabled &&
                editing &&
                editing.key === row.key &&
                editing.field === 'Existing_Quantity__c',
            discountIsEditing: editing && editing.key === row.key && editing.field === 'Discount',
            revTypeIsEditing:
                editing && editing.key === row.key && editing.field === 'Revenue_Type__c',
            qtyClass: qtyDirty ? 'editable-cell cell-dirty' : 'editable-cell',
            termClass: termDirty
                ? 'editable-cell cell-dirty'
                : termIsMissing
                    ? 'editable-cell cell-missing'
                    : 'editable-cell',
            termInputClass: termIsMissing ? 'edit-input missing-term-input' : 'edit-input',
            priceClass: priceDirty ? 'editable-cell cell-dirty' : 'editable-cell',
            existingQtyClass: existingQtyDisabled
                ? 'editable-cell cell-disabled'
                : existingQtyDirty
                    ? 'editable-cell cell-dirty'
                    : 'editable-cell',
            existingQtyDisabled,
            existingUnitPriceClass: existingUnitPriceDirty ? 'editable-cell cell-dirty' : 'editable-cell',
            discountClass: discountDirty ? 'editable-cell cell-dirty' : 'editable-cell',
            revTypeClass: revTypeDirty ? 'editable-cell cell-dirty' : 'editable-cell'
        };
    }

    isNewRevenueType(value) {
        return String(value || '').trim().toLowerCase() === 'new';
    }

    getLeafRows(rows) {
        return rows.flatMap((row) => (row.isBundle ? row.children || [] : [row]));
    }

    isPositiveInteger(value) {
        return Number.isInteger(value) && value > 0;
    }

    async handleDelete() {
        if (!this.hasSelection) {
            return;
        }

        const count = this.selectedKeys.size;
        const confirmed = await LightningConfirm.open({
            message: `Delete ${count} line item${count === 1 ? '' : 's'}? This cannot be undone.`,
            variant: 'header',
            label: 'Confirm Delete',
            theme: 'error'
        });
        if (!confirmed) {
            return;
        }

        this.isLoading = true;
        try {
            await deleteQuoteLineItems({ lineItemIds: Array.from(this.selectedKeys) });
            this.selectedKeys.clear();
            await refreshApex(this.wiredResult);
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Deleted',
                    message: `${count} line item${count === 1 ? '' : 's'} deleted.`,
                    variant: 'success'
                })
            );
        } catch (err) {
            const message = this.getErrorMessage(err);
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Delete failed',
                    message,
                    variant: 'error'
                })
            );
        } finally {
            this.isLoading = false;
        }
    }

    buildRows(wrappers) {
        let lineNum = 1;
        return wrappers.map((wrapper) => {
            if (wrapper.isBundle) {
                const key = wrapper.bundleProductId;

                if (this.expandedBundles[key] === undefined) {
                    this.expandedBundles[key] = true;
                }

                const childRows = this.buildChildren(wrapper.children, lineNum);
                const bundleSummary = this.summarizeBundle(childRows);
                lineNum += childRows.length;

                return {
                    key,
                    productName: wrapper.bundleProductName,
                    productId: wrapper.bundleProductId,
                    lineItemId: null,
                    productUrl: `/lightning/r/${OBJECT_PRODUCT}/${wrapper.bundleProductId}/view`,
                    quantity: bundleSummary.quantity,
                    contractPeriod: null,
                    contractPeriodDisplay: bundleSummary.contractPeriodDisplay,
                    listPrice: bundleSummary.listPrice,
                    displayListPriceText: this.formatCurrency(bundleSummary.listPrice),
                    unitPrice: bundleSummary.unitPrice,
                    existingQuantity: bundleSummary.existingQuantity,
                    existingUnitPrice: null,
                    existingMrr: bundleSummary.existingMrr,
                    existingTcv: bundleSummary.existingTcv,
                    margin: bundleSummary.margin,
                    displayExistingQuantityText: bundleSummary.existingQuantity ?? '',
                    displayExistingUnitPriceText: '',
                    displayExistingMrrText: this.formatCurrency(bundleSummary.existingMrr),
                    displayExistingTcvText: this.formatCurrency(bundleSummary.existingTcv),
                    displayMarginText: this.formatMargin(bundleSummary.margin),
                    mrr: bundleSummary.mrr,
                    netMrr: bundleSummary.netMrr,
                    netTcv: bundleSummary.netTcv,
                    displayMrrText: this.formatCurrency(bundleSummary.mrr),
                    displayNetMrrText: this.formatCurrency(bundleSummary.netMrr),
                    displayNetTcvText: this.formatCurrency(bundleSummary.netTcv),
                    discount: null,
                    discountDisplay: bundleSummary.discountDisplay,
                    subTotal: bundleSummary.subTotal,
                    subTotalDisplay: this.formatCurrency(bundleSummary.subTotal),
                    totalPrice: bundleSummary.totalPrice,
                    totalPriceDisplay: this.formatCurrency(bundleSummary.totalPrice),
                    monthlyTotal: bundleSummary.monthlyTotal,
                    monthlyTotalDisplay: this.formatCurrency(bundleSummary.monthlyTotal),
                    revenueType: bundleSummary.revenueType,
                    isBundle: true,
                    isExpanded: this.expandedBundles[key] !== false,
                    chevronIcon:
                        this.expandedBundles[key] !== false
                            ? 'utility:chevrondown'
                            : 'utility:chevronright',
                    selected: false,
                    indeterminate: false,
                    children: childRows
                };
            }

            lineNum++;
            return this.composeLeafRow(wrapper);
        });
    }

    summarizeBundle(childRows) {
        const summary = {
            quantity: null,
            contractPeriodDisplay: '-',
            listPrice: null,
            unitPrice: null,
            existingQuantity: null,
            existingUnitPrice: null,
            existingMrr: null,
            existingTcv: null,
            margin: null,
            mrr: null,
            netMrr: null,
            netTcv: null,
            discountDisplay: '-',
            monthlyTotal: null,
            totalPrice: null,
            revenueType: '-'
        };

        if (!childRows || childRows.length === 0) {
            return summary;
        }

        summary.quantity = this.sumNumberField(childRows, 'quantity');
        summary.listPrice = this.sumNumberField(childRows, 'listPrice');
        summary.unitPrice = this.sumNumberField(childRows, 'unitPrice');
        summary.existingQuantity = this.sumNumberField(childRows, 'existingQuantity');
        summary.existingUnitPrice = this.sumNumberField(childRows, 'existingUnitPrice');
        summary.existingMrr = this.sumNumberField(childRows, 'existingMrr');
        summary.existingTcv = this.sumNumberField(childRows, 'existingTcv');
        summary.margin = this.commonDisplayValue(childRows, 'margin', (value) => value);
        summary.mrr = this.sumNumberField(childRows, 'mrr');
        summary.netMrr = this.sumNumberField(childRows, 'netMrr');
        summary.netTcv = this.sumNumberField(childRows, 'netTcv');
        summary.subTotal = this.sumNumberField(childRows, 'subTotal');
        summary.totalPrice = this.sumNumberField(childRows, 'totalPrice');
        summary.monthlyTotal = this.sumNumberField(childRows, 'monthlyTotal');
        summary.contractPeriodDisplay = this.sumNumberField(childRows, 'contractPeriod');
        summary.discountDisplay = this.formatDecimal(this.sumNumberField(childRows, 'discount'));
        summary.revenueType = this.commonDisplayValue(childRows, 'revenueType', (value) => value);

        return summary;
    }

    sumNumberField(rows, fieldName) {
        return rows.reduce((total, row) => total + (Number(row[fieldName]) || 0), 0);
    }

    sumLineSubtotals(rows) {
        return rows.reduce((total, row) => total + this.calculateLineSubtotal(row), 0);
    }

    async deleteLineItemById(lineItemId) {
        const row = this.findLeafRow(lineItemId);
        if (!row) {
            return;
        }

        const confirmed = await LightningConfirm.open({
            message: `Delete ${row.productName}? This cannot be undone.`,
            variant: 'header',
            label: 'Confirm Delete',
            theme: 'error'
        });
        if (!confirmed) {
            return;
        }

        this.isLoading = true;
        try {
            await deleteQuoteLineItems({ lineItemIds: [lineItemId] });
            this.selectedKeys.delete(lineItemId);
            await refreshApex(this.wiredResult);
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Deleted',
                    message: `${row.productName} deleted.`,
                    variant: 'success'
                })
            );
        } catch (err) {
            const message = this.getErrorMessage(err);
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Delete failed',
                    message,
                    variant: 'error'
                })
            );
        } finally {
            this.isLoading = false;
        }
    }

    async deleteBundleById(bundleKey) {
        const bundle = this.rows.find((row) => row.isBundle && row.key === bundleKey);
        if (!bundle || !bundle.children?.length) {
            return;
        }

        const confirmed = await LightningConfirm.open({
            message: `Delete ${bundle.children.length} line item${bundle.children.length === 1 ? '' : 's'} under ${bundle.productName}? This cannot be undone.`,
            variant: 'header',
            label: 'Confirm Delete',
            theme: 'error'
        });
        if (!confirmed) {
            return;
        }

        const childIds = bundle.children.map((child) => child.key);
        this.isLoading = true;
        try {
            await deleteQuoteLineItems({ lineItemIds: childIds });
            childIds.forEach((id) => this.selectedKeys.delete(id));
            await refreshApex(this.wiredResult);
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Deleted',
                    message: `${bundle.productName} group line items deleted.`,
                    variant: 'success'
                })
            );
        } catch (err) {
            const message = this.getErrorMessage(err);
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Delete failed',
                    message,
                    variant: 'error'
                })
            );
        } finally {
            this.isLoading = false;
        }
    }

    calculateLineSubtotal(row) {
        const unitPrice = Number(row.unitPrice) || 0;
        const quantity = Number(row.quantity) || 0;
        const contractPeriod = Number(row.contractPeriod) || 0;
        return unitPrice * contractPeriod * quantity;
    }

    sumLineTotals(rows) {
        return rows.reduce((total, row) => total + this.calculateLineTotal(row), 0);
    }

    calculateLineTotal(row) {
        const subtotal = this.calculateLineSubtotal(row);
        const discount = Number(row.discount) || 0;
        return subtotal * (1 - discount / 100);
    }

    calculateMonthlyTotal(row) {
        const totalPrice = Number(row.totalPrice) || 0;
        const contractPeriod = Number(row.contractPeriod) || 0;
        if (contractPeriod <= 0) {
            return 0;
        }

        return totalPrice / contractPeriod;
    }

    commonDisplayValue(rows, fieldName, formatter) {
        const values = rows
            .map((row) => row[fieldName])
            .filter((value) => value !== null && value !== undefined && value !== '' && value !== '-');

        if (values.length === 0) {
            return '-';
        }

        if (values.length !== rows.length) {
            return 'Mixed';
        }

        const firstValue = values[0];
        const allSame = values.every((value) => value === firstValue);
        return allSame ? formatter(firstValue) : 'Mixed';
    }

    buildChildren(children, startLineNum) {
        if (!children || children.length === 0) {
            return [];
        }

        let lineNumber = startLineNum;
        return children.map((child) => ({
            ...this.composeLeafRow(child),
            lineNumber: lineNumber++
        }));
    }

    composeLeafRow(wrapper) {
        const lineItem = wrapper.lineItem;
        const displayedListPrice =
            wrapper.isCustomItem && lineItem.Custom_List_Price__c != null
                ? lineItem.Custom_List_Price__c
                : lineItem.ListPrice;
        return {
            key: lineItem.Id,
            lineItemId: lineItem.Id,
            productName: wrapper.productName,
            productId: wrapper.productId,
            productUrl: `/lightning/r/${OBJECT_QUOTE_LINE_ITEM}/${lineItem.Id}/view`,
            quantity: lineItem.Quantity,
            contractPeriod: lineItem.Contract_Period__c,
            listPrice: displayedListPrice,
            unitPrice: lineItem.UnitPrice,
            existingQuantity: lineItem.Existing_Quantity__c,
            existingUnitPrice: lineItem.Existing_Unit_Price__c,
            existingMrr: lineItem.Existing_MRR__c,
            existingTcv: lineItem.Existing_TCV__c,
            margin: lineItem.Margin__c,
            mrr: lineItem.MRR__c,
            netMrr: lineItem.Net_MRR__c,
            netTcv: lineItem.Net_TCV__c,
            displayExistingQuantityText: lineItem.Existing_Quantity__c ?? '',
            displayExistingUnitPriceText: this.formatCurrency(lineItem.Existing_Unit_Price__c),
            displayExistingMrrText: this.formatCurrency(lineItem.Existing_MRR__c),
            displayExistingTcvText: this.formatCurrency(lineItem.Existing_TCV__c),
            displayMarginText: this.formatMargin(lineItem.Margin__c),
            displayMrrText: this.formatCurrency(lineItem.MRR__c),
            displayNetMrrText: this.formatCurrency(lineItem.Net_MRR__c),
            displayNetTcvText: this.formatCurrency(lineItem.Net_TCV__c),
            unitPriceDisplay: this.formatCurrency(lineItem.UnitPrice),
            discount: lineItem.Discount,
            discountDisplay: this.formatDecimal(lineItem.Discount),
            subTotal: lineItem.Sub_Total__c,
            totalPrice: lineItem.Total_Price__c,
            monthlyTotal: lineItem.Monthly_Total__c,
            revenueType: lineItem.Revenue_Type__c || '-',
            isBundle: false,
            isExpanded: false,
            chevronIcon: null,
            selected: false,
            children: [],
            ...this.buildCustomDisplay(wrapper)
        };
    }

    buildCustomDisplay(wrapper) {
        if (!wrapper.isCustomItem) {
            return {
                isCustomItem: false,
                hasCustomDetails: false,
                detailLineOne: null,
                detailLineTwo: null,
                detailLineThree: null
            };
        }

        const detailBits = [];
        if (wrapper.customHierarchyValue) {
            const hierarchyLevel = wrapper.customHierarchyLevel || 'L2';
            detailBits.push(`${hierarchyLevel}: ${wrapper.customHierarchyValue}`);
        }
        if (wrapper.costType) {
            detailBits.push(`Cost Type: ${wrapper.costType}`);
        }

        const financeBits = [];
        if (wrapper.vendorCost != null) {
            financeBits.push(`Vendor Cost: ${this.formatCurrency(wrapper.vendorCost)}`);
        }
        if (wrapper.markupPercent != null) {
            financeBits.push(`Markup: ${wrapper.markupPercent}%`);
        }
        financeBits.push(
            wrapper.hasSupportingDocument ? 'Vendor quote/SOW uploaded' : 'Vendor quote/SOW missing'
        );

        return {
            isCustomItem: true,
            hasCustomDetails: Boolean(
                wrapper.itemDescription || detailBits.length || financeBits.length
            ),
            detailLineOne: wrapper.itemDescription || null,
            detailLineTwo: detailBits.length ? detailBits.join(' | ') : null,
            detailLineThree: financeBits.length ? financeBits.join(' | ') : null
        };
    }

    formatCurrency(value) {
        return CURRENCY_FORMATTER.format(Number(value) || 0);
    }

    getErrorMessage(error) {
        const message = error?.body?.message || error?.message || 'Unknown error';
        const normalizedMessage = message.toLowerCase();
        if (
            normalizedMessage.includes('pending approval') ||
            normalizedMessage.includes('approval is completed')
        ) {
            return APPROVAL_LOCK_TOAST_MESSAGE;
        }
        return message;
    }

    formatDecimal(value) {
        return DECIMAL_FORMATTER.format(Number(value) || 0);
    }

    formatPercent(value) {
        return `${this.formatDecimal(value)}%`;
    }

    formatMargin(value) {
        return `${MARGIN_FORMATTER.format(Number(value) || 0)}%`;
    }

    async handleRefresh() {
        await this.refreshData(true);
    }

    handleSelectAllButton() {
        if (this.hasSelection) {
            this.selectedKeys.clear();
        } else {
            this.rows.forEach((row) => {
                if (row.isBundle) {
                    row.children.forEach((child) => this.selectedKeys.add(child.key));
                } else {
                    this.selectedKeys.add(row.key);
                }
            });
        }

        this.refreshSelectionState();
    }

    handleProductClick(event) {
        event.preventDefault();
        const lineItemId = event.currentTarget.dataset.lineItemId;
        const productId = event.currentTarget.dataset.productId;

        if (lineItemId) {
            this[NavigationMixin.Navigate]({
                type: 'standard__recordPage',
                attributes: {
                    recordId: lineItemId,
                    objectApiName: OBJECT_QUOTE_LINE_ITEM,
                    actionName: 'view'
                }
            });
        } else if (productId) {
            this[NavigationMixin.Navigate]({
                type: 'standard__recordPage',
                attributes: {
                    recordId: productId,
                    objectApiName: OBJECT_PRODUCT,
                    actionName: 'view'
                }
            });
        }
    }

    handleViewAll() {
        let changed = false;

        this.rows = this.rows.map((row) => {
            if (!row.isBundle) {
                return row;
            }

            if (!row.isExpanded) {
                changed = true;
            }

            this.expandedBundles[row.key] = true;
            return {
                ...row,
                isExpanded: true,
                chevronIcon: 'utility:chevrondown'
            };
        });

        if (changed) {
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Expanded',
                    message: 'All quote line items are now visible.',
                    variant: 'success'
                })
            );
        }
    }

    handleCellClick(event) {
        const key = event.currentTarget.dataset.key;
        const field = event.currentTarget.dataset.field;
        if (this.isFieldReadOnlyForRow(key, field)) {
            return;
        }
        this.editingCell = { key, field };
        this.rows = this.applyEditState(this.rows);
    }

    handleCellChange(event) {
        const key = event.target.dataset.key;
        const field = event.target.dataset.field;
        if (this.isFieldReadOnlyForRow(key, field)) {
            return;
        }
        const rawValue = event.detail?.value ?? event.target.value;
        const isPicklist = field === 'Revenue_Type__c';
        const value = isPicklist
            ? rawValue || null
            : rawValue === '' || rawValue == null
                ? null
                : Number(rawValue);

        const current = this.dirtyById.get(key) || {};
        current[field] = value;
        if (field === 'Revenue_Type__c' && this.isNewRevenueType(value)) {
            delete current.Existing_Quantity__c;
        }
        this.dirtyById.set(key, current);

        if (isPicklist) {
            this.editingCell = null;
            this.rows = this.applyEditState(this.rows);
        }
    }

    isFieldReadOnlyForRow(key, field) {
        if (field !== 'Existing_Quantity__c') {
            return false;
        }

        const row = this.findLeafRow(key);
        if (!row) {
            return false;
        }

        const dirty = this.dirtyById.get(key) || {};
        const revenueType = 'Revenue_Type__c' in dirty ? dirty.Revenue_Type__c : row.revenueType;
        return this.isNewRevenueType(revenueType);
    }

    handleBulkTermChange(event) {
        const value = event.detail?.value ?? event.target.value;
        this.bulkTermValue =
            value === '' || value == null
                ? null
                : this.isPositiveInteger(Number(value))
                    ? Number(value)
                    : null;
    }

    async handleApplyTermToSelected() {
        if (this.applyTermDisabled) {
            return;
        }

        const termValue = this.bulkTermValue;
        const selectedKeys = Array.from(this.selectedKeys);
        const records = selectedKeys.map((key) => ({
            Id: key,
            ...(this.dirtyById.get(key) || {}),
            Contract_Period__c: termValue
        }));

        this.isLoading = true;
        try {
            await updateQuoteLineItems({ lineItems: records });
            selectedKeys.forEach((key) => this.dirtyById.delete(key));
            this.bulkTermValue = null;
            this.editingCell = null;
            await refreshApex(this.wiredResult);
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Term applied',
                    message: `Term ${termValue} saved for ${records.length} selected line item${records.length === 1 ? '' : 's'}.`,
                    variant: 'success'
                })
            );
        } catch (err) {
            const message = this.getErrorMessage(err);
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Apply term failed',
                    message,
                    variant: 'error'
                })
            );
        } finally {
            this.isLoading = false;
        }
    }

    handleCellBlur() {
        this.editingCell = null;
        this.rows = this.applyEditState(this.rows);
    }

    handleCellKeyDown(event) {
        if (event.key === 'Enter') {
            event.target.blur();
        }
    }

    handleRowAction(event) {
        const action = event.detail.value;
        const key = event.currentTarget.dataset.key;
        this.processRowAction(key, action);
    }

    handleCustomRowAction(event) {
        const action = event.currentTarget.dataset.action;
        const key = event.currentTarget.dataset.key;
        this.openActionMenuKey = null;
        this.rows = this.applyEditState(this.rows);
        this.processRowAction(key, action);
    }

    processRowAction(key, action) {

        if (action === 'edit') {
            this.navigateToLineItem(key);
        } else if (action === 'delete') {
            this.deleteLineItemById(key);
        } else if (action === 'add-sub-group') {
            this.showGroupActionPending('Add Sub Group');
        } else if (action === 'browse-catalogs') {
            this.handleOpenBrowseCatalog(key);
        } else if (action === 'delete-group') {
            this.deleteBundleById(key);
        }
    }

    navigateToLineItem(key) {
        const row = this.findLeafRow(key);
        if (!row?.lineItemId) {
            return;
        }

        this[NavigationMixin.Navigate]({
            type: 'standard__recordPage',
            attributes: {
                recordId: row.lineItemId,
                objectApiName: OBJECT_QUOTE_LINE_ITEM,
                actionName: 'view'
            }
        });
    }

    handleActionMenuToggle(event) {
        const key = event.currentTarget.dataset.key;
        this.openActionMenuKey = this.openActionMenuKey === key ? null : key;
        this.rows = this.applyEditState(this.rows);
    }

    showGroupActionPending(label) {
        this.dispatchEvent(
            new ShowToastEvent({
                title: label,
                message: `${label} action is ready in the menu. Backend behavior can be connected next.`,
                variant: 'info'
            })
        );
    }

    handleOpenBrowseCatalog(groupKey) {
        this.resetBrowseCatalogState();
        const groupRow = this.rows.find((row) => row.isBundle && row.key === groupKey);
        if (groupRow) {
            this.browseInitialBundleProductId = groupRow.productId || groupRow.key;
            this.browseInitialBundleProductName = this.cleanBundleName(groupRow.productName);
        }
        this.isBrowseCatalogOpen = true;
    }

    handleCloseBrowseCatalog() {
        this.isBrowseCatalogOpen = false;
        this.resetBrowseCatalogState();
    }

    resetBrowseCatalogState() {
        this.browseSelectedCount = 0;
        this.browseIsSaving = false;
        this.browseHasInvalidSelection = false;
        this.browseHasStandaloneSelection = false;
        this.browseHasCustomItemDraft = false;
        this.browseActiveCatalogTab = 'catalog';
        this.browseIsStandaloneReviewVisible = false;
        this.browseInitialBundleProductId = null;
        this.browseInitialBundleProductName = null;
        this.browseBundleProductId = null;
        this.browseBundleProductName = null;
    }

    cleanBundleName(name) {
        return String(name || '').replace(/^#\s*/, '');
    }

    findLeafRow(key) {
        return this.getLeafRows(this.rows).find((row) => row.key === key);
    }

    openEditModal(key) {
        const row = this.findLeafRow(key);
        if (!row) {
            return;
        }

        const dirty = this.dirtyById.get(key) || {};
        const quantity = 'Quantity' in dirty ? dirty.Quantity : row.quantity;
        const contractPeriod =
            'Contract_Period__c' in dirty ? dirty.Contract_Period__c : row.contractPeriod;
        const unitPrice = 'UnitPrice' in dirty ? dirty.UnitPrice : row.unitPrice;
        const discount = 'Discount' in dirty ? dirty.Discount : row.discount;
        const revenueType =
            'Revenue_Type__c' in dirty ? dirty.Revenue_Type__c : row.revenueType;

        this.editModal = this.buildEditModalState({
            key,
            productName: row.productName,
            listPrice: row.listPrice,
            quantity,
            contractPeriod,
            unitPrice,
            discount,
            revenueType: revenueType === '-' ? null : revenueType
        });
    }

    buildEditModalState(state) {
        const subTotal = this.calculateLineSubtotal({
            quantity: state.quantity,
            contractPeriod: state.contractPeriod,
            unitPrice: state.unitPrice
        });
        const totalPrice = this.calculateLineTotal({
            quantity: state.quantity,
            contractPeriod: state.contractPeriod,
            unitPrice: state.unitPrice,
            discount: state.discount
        });
        const monthlyTotal = this.calculateMonthlyTotal({
            totalPrice,
            contractPeriod: state.contractPeriod
        });

        return {
            ...state,
            listPriceText: this.formatCurrency(state.listPrice),
            subTotalText: this.formatCurrency(subTotal),
            totalPriceText: this.formatCurrency(totalPrice),
            monthlyTotalText: this.formatCurrency(monthlyTotal)
        };
    }

    handleEditModalChange(event) {
        const field = event.target.dataset.field;
        const rawValue = event.detail?.value ?? event.target.value;
        const isPicklist = field === 'Revenue_Type__c';
        const value = isPicklist
            ? rawValue || null
            : rawValue === '' || rawValue == null
                ? null
                : Number(rawValue);

        const propertyByField = {
            Revenue_Type__c: 'revenueType',
            UnitPrice: 'unitPrice',
            Quantity: 'quantity',
            Contract_Period__c: 'contractPeriod',
            Discount: 'discount'
        };

        this.editModal = this.buildEditModalState({
            ...this.editModal,
            [propertyByField[field]]: value
        });
    }

    handleCloseEditModal() {
        this.editModal = null;
    }

    async handleSaveEditModal() {
        if (!this.editModal) {
            return;
        }

        const record = {
            Id: this.editModal.key,
            Revenue_Type__c: this.editModal.revenueType,
            UnitPrice: this.editModal.unitPrice,
            Quantity: this.editModal.quantity,
            Contract_Period__c: this.editModal.contractPeriod,
            Discount: this.editModal.discount
        };

        this.isLoading = true;
        try {
            await updateQuoteLineItems({ lineItems: [record] });
            this.dirtyById.delete(this.editModal.key);
            this.editingCell = null;
            this.editModal = null;
            await refreshApex(this.wiredResult);
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Saved',
                    message: 'Quote line item updated.',
                    variant: 'success'
                })
            );
        } catch (err) {
            const message = this.getErrorMessage(err);
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Save failed',
                    message,
                    variant: 'error'
                })
            );
        } finally {
            this.isLoading = false;
        }
    }

    async handleSave() {
        if (!this.hasDirty) {
            return;
        }

        const records = [];
        for (const [id, changes] of this.dirtyById) {
            records.push({ Id: id, ...changes });
        }

        this.isLoading = true;
        try {
            await updateQuoteLineItems({ lineItems: records });
            this.dirtyById.clear();
            this.editingCell = null;
            await refreshApex(this.wiredResult);
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Saved',
                    message: `${records.length} line item${records.length === 1 ? '' : 's'} updated.`,
                    variant: 'success'
                })
            );
        } catch (err) {
            const message = this.getErrorMessage(err);
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Save failed',
                    message,
                    variant: 'error'
                })
            );
        } finally {
            this.isLoading = false;
        }
    }

    handleCancel() {
        this.dirtyById.clear();
        this.editingCell = null;
        this.rows = this.applyEditState(this.rows);
    }

    handleExpandCollapseAll() {
        const targetExpanded = this.anyCollapsed;
        this.rows = this.rows.map((row) => {
            if (!row.isBundle) {
                return row;
            }

            this.expandedBundles[row.key] = targetExpanded;
            return {
                ...row,
                isExpanded: targetExpanded,
                chevronIcon: targetExpanded ? 'utility:chevrondown' : 'utility:chevronright'
            };
        });
    }

    handleToggle(event) {
        const bundleKey = event.currentTarget.dataset.id;
        const currentState = this.expandedBundles[bundleKey] !== false;
        this.expandedBundles[bundleKey] = !currentState;

        this.rows = this.rows.map((row) => {
            if (row.key === bundleKey) {
                return {
                    ...row,
                    isExpanded: !currentState,
                    chevronIcon: !currentState ? 'utility:chevrondown' : 'utility:chevronright'
                };
            }

            return row;
        });
    }

    handleRowSelect(event) {
        const key = event.target.dataset.key;
        if (event.target.checked) {
            this.selectedKeys.add(key);
        } else {
            this.selectedKeys.delete(key);
        }

        this.refreshSelectionState();
    }

    handleBundleSelect(event) {
        const bundleKey = event.target.dataset.key;
        const checked = event.target.checked;
        const bundle = this.rows.find((row) => row.key === bundleKey);
        if (!bundle) {
            return;
        }

        bundle.children.forEach((child) => {
            if (checked) {
                this.selectedKeys.add(child.key);
            } else {
                this.selectedKeys.delete(child.key);
            }
        });

        this.refreshSelectionState();
    }

    handleSelectAll(event) {
        const checked = event.target.checked;
        if (checked) {
            this.rows.forEach((row) => {
                if (row.isBundle) {
                    row.children.forEach((child) => this.selectedKeys.add(child.key));
                } else {
                    this.selectedKeys.add(row.key);
                }
            });
        } else {
            this.selectedKeys.clear();
        }

        this.refreshSelectionState();
    }

    refreshSelectionState() {
        this.rows = this.rows.map((row) => {
            if (row.isBundle) {
                const total = row.children.length;
                const selectedCount = row.children.filter((child) =>
                    this.selectedKeys.has(child.key)
                ).length;

                return {
                    ...row,
                    children: row.children.map((child) => ({
                        ...child,
                        selected: this.selectedKeys.has(child.key)
                    })),
                    selected: total > 0 && selectedCount === total,
                    indeterminate: selectedCount > 0 && selectedCount < total
                };
            }

            return { ...row, selected: this.selectedKeys.has(row.key) };
        });
    }

    renderedCallback() {
        this.template.querySelectorAll('input.bundle-checkbox').forEach((element) => {
            element.indeterminate = element.dataset.indeterminate === 'true';
        });

        const masterCheckbox = this.template.querySelector('input.master-checkbox');
        if (masterCheckbox) {
            masterCheckbox.indeterminate = this.someSelected;
        }

        const activeEditInput =
            this.editingCell &&
            this.template.querySelector('lightning-input.edit-input[data-editing="true"]');
        if (activeEditInput) {
            activeEditInput.focus();
        }
    }
}