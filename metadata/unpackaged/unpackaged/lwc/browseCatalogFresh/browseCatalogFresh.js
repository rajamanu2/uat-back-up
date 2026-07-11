import { LightningElement, api, track } from 'lwc';
import getProducts from '@salesforce/apex/BrowseCatalogController.getProducts';
import createQuoteLineItems from '@salesforce/apex/BundleProductController.createQuoteLineItems';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { RefreshEvent } from 'lightning/refresh';

const PAGE_SIZE = 10;
const BROWSE_CATALOG_REFRESH_EVENT = 'browsecatalogrefresh';
const MIN_FILTER_SEARCH_LENGTH = 3;
const SEARCH_DEBOUNCE_MS = 250;
const DEFAULT_CUSTOM_PRODUCT_NAME = 'Custom Product';
const HIERARCHY_LEVELS = ['l1', 'l2', 'l3', 'l4'];
const HIERARCHY_FIELD_OPTIONS = [
  { label: 'L1', value: 'l1' },
  { label: 'L2', value: 'l2' },
  { label: 'L3', value: 'l3' },
  { label: 'L4', value: 'l4' },
];
const CUSTOM_HIERARCHY_FIELD_OPTIONS = HIERARCHY_FIELD_OPTIONS.filter(
  (option) => option.value !== 'l1'
);
const CUSTOM_HIERARCHY_LEVELS = HIERARCHY_LEVELS.filter((level) => level !== 'l1');

export default class BrowseCatalogFresh extends LightningElement {
  @api recordId;
  @api initialBundleProductId;
  @api initialBundleProductName;

  @track products = [];
  @track isLoading = true;
  @track isSaving = false;
  @track errorMessage = '';
  @track searchTerm = '';
  @track searchInputTerm = '';
  @track activeFilters = [];
  @track filteredCatalogProducts = [];
  @track isFilterPanelOpen = false;
  @track draftFilterField = 'l1';
  @track draftFilterOperator = 'contains';
  @track draftFilterValue = '';
  @track currentPage = 1;
  @track activeCatalogTab = 'catalog';
  @track customItemName = DEFAULT_CUSTOM_PRODUCT_NAME;
  @track customItemDescription = '';
  @track customItemHierarchyLevel = 'l2';
  @track customItemHierarchyValue = '';
  @track customHierarchySelections = [];
  @track customItemQuantity = 1;
  @track customItemContractPeriod = null;
  @track customItemUnitPrice = '';
  @track customItemVendorCost = '';
  @track customItemMarkupPercent = '';
  @track customItemCostType = '';
  @track customItemUploadedFiles = [];
  @track isStandaloneReviewVisible = false;
  @track customSectionState = {
    details: true,
    classification: true,
    commercials: true,
    files: true,
  };
  filterSequence = 0;
  searchDebounceTimeout;
  hasOpenedInitialBundle = false;

  connectedCallback() {
    this.customItemName = DEFAULT_CUSTOM_PRODUCT_NAME;
    this.loadProducts();
  }

  disconnectedCallback() {
    this.clearSearchDebounce();
  }

  get filteredProducts() {
    return this.filteredCatalogProducts;
  }

  get hasFilteredProducts() {
    return this.filteredProducts.length > 0;
  }

  get totalPages() {
    const total = Math.ceil(this.filteredProducts.length / PAGE_SIZE);
    return total > 0 ? total : 1;
  }

  get normalizedCurrentPage() {
    return Math.min(this.currentPage, this.totalPages);
  }

  get paginatedProducts() {
    const startIndex = (this.normalizedCurrentPage - 1) * PAGE_SIZE;
    return this.filteredProducts.slice(startIndex, startIndex + PAGE_SIZE);
  }

  get hasPreviousPage() {
    return this.filteredProducts.length > 0 && this.normalizedCurrentPage > 1;
  }

  get hasNextPage() {
    return this.filteredProducts.length > 0 && this.normalizedCurrentPage < this.totalPages;
  }

  get previousDisabled() {
    return !this.hasPreviousPage;
  }

  get nextDisabled() {
    return !this.hasNextPage;
  }

  get pageSummary() {
    if (!this.filteredProducts.length) {
      return '0 products';
    }

    const startIndex = (this.normalizedCurrentPage - 1) * PAGE_SIZE + 1;
    const endIndex = Math.min(startIndex + PAGE_SIZE - 1, this.filteredProducts.length);
    return `${startIndex}-${endIndex} of ${this.filteredProducts.length}`;
  }

  get selectedStandaloneProducts() {
    return this.products.filter(
      (product) => product.isStandalone && product.isSelected
    );
  }

  get selectedStandaloneCount() {
    return this.selectedStandaloneProducts.length;
  }

  get selectedStandaloneReviewItems() {
    return this.selectedStandaloneProducts.map((product) => ({
      id: product.id,
      name: product.name,
      quantity: product.quantity,
      contractPeriod: product.contractPeriod,
      dataCenter: product.dataCenter,
      hasDataCenter: Boolean(product.dataCenter),
      summaryText: `Qty ${product.quantity} | Term ${product.contractPeriod} Month(s)`,
      dataCenterText: product.dataCenter ? `DC ${product.dataCenter}` : '',
      hierarchyText: product.hierarchyBadges.map((badge) => badge.value).join(' | '),
      hasHierarchyText: product.hierarchyBadges.length > 0,
      removeLabel: `Remove ${product.name} from review`,
    }));
  }

  get selectedStandaloneCountLabel() {
    return `${this.selectedStandaloneCount} selected`;
  }

  get standaloneReviewGroupCount() {
    return this.selectedStandaloneCount > 0 ? 1 : 0;
  }

  get totalStandaloneReviewQuantity() {
    return this.selectedStandaloneProducts.reduce(
      (total, product) => total + this.normalizeQuantity(product.quantity),
      0
    );
  }

  get showStandaloneReview() {
    return this.isCatalogTab && this.isStandaloneReviewVisible && this.selectedStandaloneCount > 0;
  }

  get showCatalogSelectionList() {
    return this.isCatalogTab && !this.showStandaloneReview;
  }

  get isCatalogTab() {
    return this.activeCatalogTab === 'catalog';
  }

  get isCustomTab() {
    return this.activeCatalogTab === 'custom';
  }

  get browseCatalogShellClass() {
    return `browse-catalog-shell ${this.isCustomTab ? 'browse-catalog-shell--custom' : ''}`.trim();
  }

  get catalogSurfaceClass() {
    return `catalog-surface ${this.isCustomTab ? 'catalog-surface--custom' : ''}`.trim();
  }

  get catalogTabClass() {
    return `catalog-tab ${this.isCatalogTab ? 'is-active' : ''}`;
  }

  get customTabClass() {
    return `catalog-tab ${this.isCustomTab ? 'is-active' : ''}`;
  }

  get hasCustomItemDraft() {
    return Boolean(
      this.customItemDescription.trim() ||
        this.normalizeDecimal(this.customItemUnitPrice) !== null ||
        this.normalizeDecimal(this.customItemVendorCost) !== null ||
        this.normalizeDecimal(this.customItemMarkupPercent) !== null ||
        this.customHierarchySelections.length > 0 ||
        this.customItemHierarchyValue.trim() ||
        this.customItemCostType.trim() ||
        this.normalizeContractPeriod(this.customItemContractPeriod) !== null ||
        this.normalizeQuantity(this.customItemQuantity) > 1 ||
        this.hasUploadedCustomFiles
    );
  }

  get selectedItemCount() {
    return this.selectedStandaloneCount + (this.hasCustomItemDraft ? 1 : 0);
  }

  get customHierarchyLevelOptions() {
    const availableFields = new Set(this.availableCustomHierarchyFields);
    return CUSTOM_HIERARCHY_FIELD_OPTIONS.filter((option) => availableFields.has(option.value));
  }

  get selectedCustomL2Value() {
    return this.getCustomHierarchySelectionValue('l2') || '';
  }

  get selectedCustomL3Value() {
    return this.getCustomHierarchySelectionValue('l3') || '';
  }

  get selectedCustomL4Value() {
    return this.getCustomHierarchySelectionValue('l4') || '';
  }

  get customL2Options() {
    return this.buildCustomHierarchyDropdownOptions('l2', 'Select L2');
  }

  get customL3Options() {
    return this.buildCustomHierarchyDropdownOptions('l3', 'Select L3');
  }

  get customL4Options() {
    return this.buildCustomHierarchyDropdownOptions('l4', 'Select L4');
  }

  get selectedCustomHierarchyLabel() {
    return this.getHierarchyFieldLabel(this.customItemHierarchyLevel);
  }

  get customHierarchyValuePlaceholder() {
    return `Search ${this.selectedCustomHierarchyLabel} product`;
  }

  get customHierarchyValueOptions() {
    const normalizedValue = this.normalizeSearchText(this.customItemHierarchyValue);
    if (normalizedValue.length < MIN_FILTER_SEARCH_LENGTH) {
      return [];
    }

    return this.getCustomHierarchyOptions(this.customItemHierarchyLevel).filter((value) =>
      this.normalizeSearchText(value).includes(normalizedValue)
    );
  }

  get hasCustomHierarchySelections() {
    return this.customHierarchySelections.length > 0;
  }

  get customHierarchySelectionPills() {
    return this.customHierarchySelections.map((filter) => ({
      ...filter,
      summary: this.formatFilterSummary(filter),
    }));
  }

  get availableCustomHierarchyFields() {
    return CUSTOM_HIERARCHY_LEVELS;
  }

  get normalizedCustomHierarchyValue() {
    return this.normalizeSearchText(this.customItemHierarchyValue);
  }

  get hasMinimumCustomHierarchyValue() {
    return this.normalizedCustomHierarchyValue.length >= MIN_FILTER_SEARCH_LENGTH;
  }

  get resolvedCustomHierarchyValue() {
    return this.resolveCustomHierarchyValue(
      this.customItemHierarchyLevel,
      this.customItemHierarchyValue
    );
  }

  get addCustomHierarchyDisabled() {
    return !this.hasMinimumCustomHierarchyValue || !this.resolvedCustomHierarchyValue;
  }

  get clearCustomHierarchyDisabled() {
    return !this.hasCustomHierarchySelections && !this.customItemHierarchyValue.trim();
  }

  get hasUploadedCustomFiles() {
    return this.customItemUploadedFiles.length > 0;
  }

  get uploadedCustomFiles() {
    return this.customItemUploadedFiles;
  }

  isCustomSectionActive(sectionName) {
    return Boolean(this.customSectionState?.[sectionName]);
  }

  get customSectionNavItems() {
    return [
      {
        key: 'details',
        label: 'Item Details',
        caption: 'Name and description',
        className: this.getCustomSectionNavClass('details'),
        isActive: this.isCustomSectionActive('details'),
        toggleSymbol: this.isCustomSectionActive('details') ? '−' : '+',
      },
      {
        key: 'classification',
        label: 'Classification',
        caption: 'L2 to L4 and cost type',
        className: this.getCustomSectionNavClass('classification'),
        isActive: this.isCustomSectionActive('classification'),
        toggleSymbol: this.isCustomSectionActive('classification') ? '−' : '+',
      },
      {
        key: 'commercials',
        label: 'Commercials',
        caption: 'Price, markup, quantity, term',
        className: this.getCustomSectionNavClass('commercials'),
        isActive: this.isCustomSectionActive('commercials'),
        toggleSymbol: this.isCustomSectionActive('commercials') ? '−' : '+',
      },
      {
        key: 'files',
        label: 'Files',
        caption: 'Vendor quote or SOW',
        className: this.getCustomSectionNavClass('files'),
        isActive: this.isCustomSectionActive('files'),
        toggleSymbol: this.isCustomSectionActive('files') ? '−' : '+',
      },
    ];
  }

  get customItemDetailsSummary() {
    const description = this.customItemDescription.trim();
    return description
      ? `${this.customItemName} • ${description}`
      : `${this.customItemName} • Add the quote-facing description`;
  }

  get customClassificationSummary() {
    const parts = [];
    const hierarchyPath = this.getCustomHierarchyPathValue();
    if (hierarchyPath) {
      parts.push(hierarchyPath);
    }
    if (this.customItemCostType.trim()) {
      parts.push(`Cost Type: ${this.customItemCostType.trim()}`);
    }

    return parts.length ? parts.join(' • ') : 'Pick L2 to L4 and define the cost type';
  }

  get customCommercialsSummary() {
    const parts = [];
    const salesPrice = this.customItemCalculatedSalesPrice;
    if (salesPrice !== null) {
      parts.push(`Sales ${salesPrice.toFixed(2)}`);
    }

    parts.push(`Qty ${this.normalizeQuantity(this.customItemQuantity)}`);

    const contractPeriod = this.normalizeContractPeriod(this.customItemContractPeriod);
    if (contractPeriod !== null) {
      parts.push(`Term ${contractPeriod} month(s)`);
    }

    return parts.join(' • ');
  }

  get customSupportingDocumentSummary() {
    return this.hasUploadedCustomFiles
      ? `${this.customItemUploadedFiles.length} file(s) attached`
      : 'Optional vendor quote or SOW';
  }

  get isCustomDetailsSectionActive() {
    return this.isCustomSectionActive('details');
  }

  get isCustomClassificationSectionActive() {
    return this.isCustomSectionActive('classification');
  }

  get isCustomCommercialsSectionActive() {
    return this.isCustomSectionActive('commercials');
  }

  get isCustomFilesSectionActive() {
    return this.isCustomSectionActive('files');
  }

  get customDetailsToggleSymbol() {
    return this.isCustomDetailsSectionActive ? '−' : '+';
  }

  get customClassificationToggleSymbol() {
    return this.isCustomClassificationSectionActive ? '−' : '+';
  }

  get customCommercialsToggleSymbol() {
    return this.isCustomCommercialsSectionActive ? '−' : '+';
  }

  get customFilesToggleSymbol() {
    return this.isCustomFilesSectionActive ? '−' : '+';
  }

  get customSummaryHierarchyPath() {
      return this.getCustomHierarchyPathValue() || 'Not selected';
    }

  get customCostTypeOptions() {
      return [
        { label: 'One Time', value: 'One Time' },
        { label: 'Recurring', value: 'Recurring' }
      ];
    }
  
  get customSummaryCostType() {
      return this.customItemCostType.trim() || 'Not provided';
    }

  get customSummaryVendorCost() {
    const vendorCost = this.normalizeDecimal(this.customItemVendorCost);
    return vendorCost !== null ? vendorCost.toFixed(2) : '0.00';
  }

  get customSummaryMarkup() {
    const markupPercent = this.normalizeDecimal(this.customItemMarkupPercent);
    return markupPercent !== null ? `${markupPercent.toFixed(1)}%` : '0.0%';
  }

  get customSummarySalesPrice() {
    return this.customItemCalculatedSalesPrice !== null
      ? this.customItemCalculatedSalesPrice.toFixed(2)
      : '0.00';
  }

  get customSummaryQuantity() {
    return this.normalizeQuantity(this.customItemQuantity);
  }

  get customSummaryTerm() {
    const contractPeriod = this.normalizeContractPeriod(this.customItemContractPeriod);
    return contractPeriod !== null ? `${contractPeriod} month(s)` : 'Not set';
  }

  get customReviewFileStatus() {
    return this.hasUploadedCustomFiles
      ? `${this.customItemUploadedFiles.length} file(s) uploaded`
      : 'No file uploaded';
  }

  get showCustomItemSuggestedPrice() {
    return false;
  }

  get customItemSuggestedPrice() {
    return this.customItemCalculatedSalesPrice;
  }

  get customItemCalculatedSalesPrice() {
    const vendorCost = this.normalizeDecimal(this.customItemVendorCost);
    const markupPercent = this.normalizeDecimal(this.customItemMarkupPercent);
    if (vendorCost === null || markupPercent === null) {
      return null;
    }

    return vendorCost * (1 + markupPercent / 100);
  }

  get customItemSuggestedPriceText() {
    return this.customItemSuggestedPrice !== null
      ? this.formatCurrency(this.customItemSuggestedPrice)
      : '';
  }

  get customItemCalculatedSalesPriceDisplay() {
    return this.customItemCalculatedSalesPrice !== null
      ? this.customItemCalculatedSalesPrice.toFixed(2)
      : '';
  }

  get hasInvalidCustomItem() {
    if (!this.hasCustomItemDraft) {
      return false;
    }

    const unitPrice = this.customItemCalculatedSalesPrice;
    const vendorCost = this.normalizeDecimal(this.customItemVendorCost);
    const markupPercent = this.normalizeDecimal(this.customItemMarkupPercent);

    return (
      !this.customItemName.trim() ||
      this.normalizeQuantity(this.customItemQuantity) < 1 ||
      !this.hasValidContractPeriod(this.customItemContractPeriod) ||
      unitPrice === null ||
      unitPrice <= 0 ||
      vendorCost === null ||
      vendorCost < 0 ||
      markupPercent === null ||
      markupPercent < 0
    );
  }

  get customInlineSaveDisabled() {
    return this.isSaving || !this.hasCustomItemDraft || this.hasInvalidCustomItem;
  }

  get allFilterFieldOptions() {
    return HIERARCHY_FIELD_OPTIONS;
  }

  get selectedL1FilterValue() {
    return this.activeFilters.find((filter) => filter.field === 'l1')?.value || '';
  }

  get selectedL2FilterValue() {
    return this.activeFilters.find((filter) => filter.field === 'l2')?.value || '';
  }

  get selectedL3FilterValue() {
    return this.activeFilters.find((filter) => filter.field === 'l3')?.value || '';
  }

  get l1FilterOptions() {
    return this.buildInlineHierarchyFilterOptions('l1', 'All L1');
  }

  get l2FilterOptions() {
    return this.buildInlineHierarchyFilterOptions('l2', 'All L2');
  }

  get l3FilterOptions() {
    return this.buildInlineHierarchyFilterOptions('l3', 'All L3');
  }

  get filterFieldOptions() {
    const availableFields = new Set(this.availableFilterFields);
    return this.allFilterFieldOptions.filter((option) => availableFields.has(option.value));
  }

  get availableFilterFields() {
    const activeFields = new Set(this.activeFilters.map((filter) => filter.field));
    const deepestActiveIndex = this.activeFilters.reduce(
      (deepestIndex, filter) => Math.max(deepestIndex, this.getHierarchyLevelIndex(filter.field)),
      -1
    );
    const highestAvailableIndex = Math.min(deepestActiveIndex + 1, HIERARCHY_LEVELS.length - 1);
    const visibleFields = new Set(['l1']);

    HIERARCHY_LEVELS.slice(0, highestAvailableIndex + 1).forEach((field) =>
      visibleFields.add(field)
    );
    activeFields.forEach((field) => visibleFields.add(field));

    return HIERARCHY_LEVELS.filter((field) => visibleFields.has(field));
  }

  get filterOperatorOptions() {
    return [
      { label: 'Contains', value: 'contains' },
      { label: 'Equals', value: 'equals' },
      { label: 'Starts With', value: 'starts_with' },
      { label: 'Has Value', value: 'has_value' },
      { label: 'Is Blank', value: 'is_blank' },
    ];
  }

  get selectedDraftFilterProperty() {
    return this.getHierarchyProperty(this.draftFilterField);
  }

  get selectedDraftFilterLabel() {
    const selectedOption = this.allFilterFieldOptions.find(
      (option) => option.value === this.draftFilterField
    );
    return selectedOption ? selectedOption.label : 'L1';
  }

  get draftFilterValuePlaceholder() {
    return `Search ${this.selectedDraftFilterLabel} product`;
  }

  get draftFilterValueOptions() {
    return this.getFilterOptions(this.draftFilterField);
  }

  get hasActiveFilters() {
    return this.activeFilters.length > 0;
  }

  get activeFilterCount() {
    return this.activeFilters.length;
  }

  get activeFilterPills() {
    return this.activeFilters.map((filter) => ({
      ...filter,
      summary: this.formatFilterSummary(filter),
    }));
  }

  get showDraftFilterValueInput() {
    return !['has_value', 'is_blank'].includes(this.draftFilterOperator);
  }

  get normalizedDraftFilterValue() {
    return this.normalizeSearchText(this.draftFilterValue);
  }

  get hasMinimumDraftFilterValue() {
    return this.normalizedDraftFilterValue.length >= MIN_FILTER_SEARCH_LENGTH;
  }

  get applyFilterDisabled() {
    return this.showDraftFilterValueInput && !this.hasMinimumDraftFilterValue;
  }

  get clearFiltersDisabled() {
    return !this.hasActiveFilters;
  }

  get filterTriggerClass() {
    return `filter-trigger ${this.isFilterPanelOpen ? 'is-open' : ''}`;
  }

  get hasInvalidSelectedStandalone() {
    return this.selectedStandaloneProducts.some(
      (product) => !this.hasValidContractPeriod(product.contractPeriod)
    );
  }

  loadProducts() {
    this.isLoading = true;
    this.errorMessage = '';

    return getProducts()
      .then((result) => {
        this.products = result.map((product) => this.normalizeProduct(product));
        this.refreshFilteredProducts();
        this.isLoading = false;
        this.openInitialBundleContext();
        this.notifySelectionChange();
      })
      .catch((error) => {
        // eslint-disable-next-line no-console
        console.error('Error loading products:', error);
        this.errorMessage = 'Error loading products. Please try again.';
        this.isLoading = false;
        this.notifySelectionChange();

        this.dispatchEvent(
          new ShowToastEvent({
            title: 'Error',
            message: 'Failed to load products',
            variant: 'error',
          })
        );
      });
  }

  normalizeProduct(product, overrides = {}) {
    const productType = overrides.productType || product.productType || 'Standalone';
    const isBundle = productType === 'Bundle';
    const isStandalone = !isBundle;
    const unit = overrides.unit || product.unit || 'Each';
    const upcL1 = overrides.upcL1 ?? product.upcL1 ?? null;
    const upcL2 = overrides.upcL2 ?? product.upcL2 ?? null;
    const upcL3 = overrides.upcL3 ?? product.upcL3 ?? null;
    const upcL4 = overrides.upcL4 ?? product.upcL4 ?? null;
    const quantity = this.normalizeQuantity(overrides.quantity ?? product.quantity ?? 1);
    const contractPeriod = this.normalizeContractPeriod(
      overrides.contractPeriod ?? product.contractPeriod
    );
    const allowedDataCenters = overrides.allowedDataCenters ?? product.allowedDataCenters ?? '';
    const dataCenterOptions = this.parseDataCenterOptions(allowedDataCenters);
    const dataCenter = this.normalizeDataCenter(
      overrides.dataCenter ?? product.dataCenter ?? this.getDefaultDataCenter(dataCenterOptions)
    );
    const isSelected = isStandalone && Boolean(overrides.isSelected ?? product.isSelected);
    const typeLabel = isBundle ? 'Bundle Product' : 'Standalone Product';
    const hierarchyBadges = this.buildHierarchyBadges({ upcL1, upcL2, upcL3, upcL4 });

    return {
      ...product,
      ...overrides,
      productType,
      isBundle,
      isStandalone,
      isSelected,
      upcL1,
      upcL2,
      upcL3,
      upcL4,
      allowedDataCenters,
      dataCenterOptions,
      dataCenter,
      contractPeriod,
      typeLabel,
      hierarchyBadges,
      hasHierarchyBadges: hierarchyBadges.length > 0,
      helperText: isBundle ? 'Click anywhere on this row to configure groups.' : '',
      quantity,
      unitLabel: unit,
      globalSearchTerms: this.buildSearchTerms([product.name, typeLabel, upcL1, upcL2, upcL3, upcL4]),
      showSelection: isStandalone,
      showTermInput: isStandalone,
      showDataCenterInput: isStandalone && dataCenterOptions.length > 0,
      showQuantity: isStandalone,
      showSettings: isBundle,
      cardClass: `product-card ${isBundle ? 'product-card--bundle' : 'product-card--standalone'}`,
      rowClass: `product-row ${isBundle ? 'product-row--bundle' : 'product-row--standalone'}`,
      settingsButtonClass: 'settings-button enabled',
      settingsTitle: 'Configure bundle',
      decreaseQuantityLabel: `Decrease quantity for ${product.name}`,
      increaseQuantityLabel: `Increase quantity for ${product.name}`,
    };
  }

  buildHierarchyBadges({ upcL1, upcL2, upcL3, upcL4 }) {
    return [
      { key: 'l1', label: 'L1', value: upcL1 },
      { key: 'l2', label: 'L2', value: upcL2 },
      { key: 'l3', label: 'L3', value: upcL3 },
      { key: 'l4', label: 'L4', value: upcL4 },
    ].filter((badge) => badge.value);
  }

  normalizeQuantity(value) {
    const quantity = parseInt(value, 10);
    return Number.isNaN(quantity) || quantity < 1 ? 1 : quantity;
  }

  normalizeContractPeriod(value) {
    if (value === null || value === undefined || value === '') {
      return null;
    }

    const contractPeriod = parseInt(value, 10);
    return Number.isNaN(contractPeriod) || contractPeriod < 1 ? null : contractPeriod;
  }

  normalizeDataCenter(value) {
    return typeof value === 'string' ? value.trim() : '';
  }

  parseDataCenterOptions(value) {
    if (!value) {
      return [];
    }

    return String(value)
      .split(';')
      .map((entry) => entry.trim())
      .filter(Boolean)
      .map((entry) => ({ label: entry, value: entry }));
  }

  getDefaultDataCenter(options) {
    return options.length === 1 ? options[0].value : '';
  }

  normalizeDecimal(value) {
    if (value === null || value === undefined || value === '') {
      return null;
    }

    const normalizedValue = String(value).trim().replace(',', '.');
    if (!normalizedValue || normalizedValue === '.') {
      return null;
    }

    const parsedValue = Number(normalizedValue);
    return Number.isFinite(parsedValue) ? parsedValue : null;
  }

  formatDecimalForDisplay(value) {
    const decimalValue = this.normalizeDecimal(value);
    if (decimalValue === null) {
      return '';
    }

    const normalizedValue = String(value).trim().replace(',', '.');
    if (normalizedValue.endsWith('.')) {
      return `${normalizedValue}0`;
    }

    if (normalizedValue.startsWith('-.')) {
      return normalizedValue.replace('-.', '-0.');
    }

    if (normalizedValue.startsWith('.')) {
      return `0${normalizedValue}`;
    }

    return normalizedValue.includes('.') ? normalizedValue : `${decimalValue}.0`;
  }

  hasValidContractPeriod(value) {
    return this.normalizeContractPeriod(value) !== null;
  }

  formatCurrency(value) {
    return new Intl.NumberFormat('en-US', {
      style: 'currency',
      currency: 'USD',
      maximumFractionDigits: 2,
    }).format(value);
  }

  normalizeSearchText(value) {
    return String(value || '')
      .toLowerCase()
      .replace(/[^a-z0-9]+/gi, ' ')
      .trim()
      .replace(/\s+/g, ' ');
  }

  buildSearchTerms(values) {
    return [
      ...new Set(
        values
          .map((value) => this.normalizeSearchText(value))
          .filter(Boolean)
          .flatMap((value) => value.split(' '))
          .filter(Boolean)
      ),
    ];
  }

  getHierarchyLevelIndex(level) {
    return HIERARCHY_LEVELS.indexOf(level);
  }

  getHierarchyProperty(level) {
    return `upc${level.charAt(0).toUpperCase()}${level.slice(1)}`;
  }

  getDescendantHierarchyLevels(level) {
    const levelIndex = this.getHierarchyLevelIndex(level);
    return levelIndex === -1 ? [] : HIERARCHY_LEVELS.slice(levelIndex + 1);
  }

  getAncestorHierarchyFilters(level, filters = this.activeFilters) {
    const levelIndex = this.getHierarchyLevelIndex(level);
    return filters.filter((filter) => this.getHierarchyLevelIndex(filter.field) < levelIndex);
  }

  getProductsMatchingHierarchyFilters(filters = this.activeFilters) {
    return this.products.filter((product) =>
      filters.every((filter) => this.matchesConfiguredFilter(product, filter))
    );
  }

  refreshFilteredProducts(options = {}) {
    const { resetPage = true } = options;
    const normalizedSearchKey = this.normalizeSearchText(this.searchTerm);
    const queryTerms = normalizedSearchKey ? this.buildSearchTerms([normalizedSearchKey]) : [];
    const matchingProducts = this.getProductsMatchingHierarchyFilters().filter(
      (product) => !queryTerms.length || this.matchesSearchQuery(product.globalSearchTerms, queryTerms)
    );

    const bundleProducts = matchingProducts
      .filter((product) => product.isBundle)
      .sort((first, second) => first.name.localeCompare(second.name));

    const standaloneProducts = matchingProducts
      .filter((product) => product.isStandalone)
      .sort((first, second) => first.name.localeCompare(second.name));

    this.filteredCatalogProducts = [...bundleProducts, ...standaloneProducts];

    if (resetPage) {
      this.currentPage = 1;
      return;
    }

    this.currentPage = Math.min(this.currentPage, this.totalPages);
  }

  sortFiltersByHierarchy(filters) {
    return [...filters].sort((first, second) => {
      const byLevel =
        this.getHierarchyLevelIndex(first.field) - this.getHierarchyLevelIndex(second.field);
      return byLevel !== 0 ? byLevel : first.id.localeCompare(second.id);
    });
  }

  ensureValidDraftFilterField() {
    if (!this.availableFilterFields.includes(this.draftFilterField)) {
      this.draftFilterField =
        this.availableFilterFields[this.availableFilterFields.length - 1] || 'l1';
      this.draftFilterValue = '';
    }
  }

  getHierarchyFieldLabel(level) {
    const selectedOption = this.allFilterFieldOptions.find((option) => option.value === level);
    return selectedOption ? selectedOption.label : 'L1';
  }

  matchesSearchQuery(sourceValues, query) {
    const sourceTerms = Array.isArray(sourceValues)
      ? sourceValues.filter(Boolean)
      : this.buildSearchTerms([sourceValues]);
    const queryTerms = Array.isArray(query) ? query : this.buildSearchTerms([query]);

    return queryTerms.every((queryTerm) =>
      sourceTerms.some(
        (sourceTerm) =>
          sourceTerm === queryTerm ||
          sourceTerm.startsWith(queryTerm) ||
          (queryTerm.length > 2 && sourceTerm.includes(queryTerm))
      )
    );
  }

  matchesConfiguredFilter(product, filter) {
    const fieldValue = product[this.getHierarchyProperty(filter.field)];
    const normalizedFieldValue = this.normalizeSearchText(fieldValue);
    const normalizedFilterValue = this.normalizeSearchText(filter.value);

    switch (filter.operator) {
      case 'equals':
        return normalizedFieldValue === normalizedFilterValue;
      case 'starts_with':
        return normalizedFilterValue
          ? normalizedFieldValue.startsWith(normalizedFilterValue)
          : Boolean(normalizedFieldValue);
      case 'has_value':
        return Boolean(normalizedFieldValue);
      case 'is_blank':
        return !normalizedFieldValue;
      case 'contains':
      default:
        return normalizedFilterValue
          ? normalizedFieldValue.includes(normalizedFilterValue)
          : Boolean(normalizedFieldValue);
    }
  }

  getFilterOptions(level) {
    const fieldName = this.getHierarchyProperty(level);
    const scopedProducts = this.getProductsMatchingHierarchyFilters(
      this.getAncestorHierarchyFilters(level)
    );

      return [...new Set(scopedProducts.map((product) => product[fieldName]).filter(Boolean))].sort(
        (first, second) => first.localeCompare(second)
      );
    }

  buildInlineHierarchyFilterOptions(level, defaultLabel) {
    return [
      { label: defaultLabel, value: '' },
      ...this.getFilterOptions(level).map((value) => ({
        label: value,
        value,
      })),
    ];
  }

  buildCustomHierarchyDropdownOptions(level, defaultLabel) {
    return [
      { label: defaultLabel, value: '' },
      ...this.getCustomHierarchyOptions(level).map((value) => ({
        label: value,
        value,
      })),
    ];
  }

  getCustomHierarchyOptions(level, selections = this.customHierarchySelections) {
    const fieldName = this.getHierarchyProperty(level);
    const scopedProducts = this.products;

    return [...new Set(scopedProducts.map((product) => product[fieldName]).filter(Boolean))].sort(
      (first, second) => first.localeCompare(second)
    );
  }

  getCustomSectionNavClass(sectionName) {
    return `custom-section-nav-pill ${
      this.isCustomSectionActive(sectionName) ? 'custom-section-nav-pill--active' : ''
    }`;
  }

  resolveCustomHierarchyValue(level, rawValue, selections = this.customHierarchySelections) {
    const draftValue = String(rawValue || '').trim();
    if (!draftValue) {
      return null;
    }

    const normalizedDraftValue = this.normalizeSearchText(draftValue);
    const hierarchyOptions = this.getCustomHierarchyOptions(level, selections);
    const exactMatch = hierarchyOptions.find(
      (option) => this.normalizeSearchText(option) === normalizedDraftValue
    );
    if (exactMatch) {
      return exactMatch;
    }

    const matchingOptions = hierarchyOptions.filter((option) =>
      this.normalizeSearchText(option).includes(normalizedDraftValue)
    );

    return matchingOptions.length === 1 ? matchingOptions[0] : null;
  }

  buildCustomHierarchySelectionsForSave() {
    const draftValue = this.resolveCustomHierarchyValue(
      this.customItemHierarchyLevel,
      this.customItemHierarchyValue
    );
    if (!draftValue) {
      return this.customHierarchySelections;
    }

    const field = this.availableCustomHierarchyFields.includes(this.customItemHierarchyLevel)
      ? this.customItemHierarchyLevel
      : this.availableCustomHierarchyFields[this.availableCustomHierarchyFields.length - 1] || 'l2';
    const retainedSelections = this.customHierarchySelections.filter(
      (filter) => filter.field !== field
    );

    return this.sortFiltersByHierarchy([
      ...retainedSelections,
      {
        id: `custom-${field}`,
        field,
        operator: 'contains',
        value: draftValue,
      },
    ]);
  }

  getCustomHierarchyPathValue(selections = this.customHierarchySelections) {
    return selections.map((filter) => this.formatFilterSummary(filter)).join(' | ');
  }

  getCustomHierarchySelectionValue(level, selections = this.customHierarchySelections) {
    const selection = selections.find((filter) => filter.field === level);
    return selection ? selection.value : null;
  }

  getCustomHierarchyLevelForSave(selections = this.customHierarchySelections) {
    const deepestSelection = selections.reduce(
      (deepest, filter) =>
        !deepest ||
        this.getHierarchyLevelIndex(filter.field) > this.getHierarchyLevelIndex(deepest.field)
          ? filter
          : deepest,
      null
    );

    return deepestSelection ? deepestSelection.field : this.customItemHierarchyLevel;
  }

  updateProduct(productId, updates) {
    const productIndex = this.products.findIndex((product) => product.id === productId);
    if (productIndex === -1) {
      return;
    }

    const currentProduct = this.products[productIndex];
    const updatedProduct = this.normalizeProduct(currentProduct, {
      ...currentProduct,
      ...updates,
    });

    const nextProducts = [...this.products];
    nextProducts[productIndex] = updatedProduct;
    this.products = nextProducts;

    const filteredIndex = this.filteredCatalogProducts.findIndex((product) => product.id === productId);
    if (filteredIndex !== -1) {
      const nextFilteredProducts = [...this.filteredCatalogProducts];
      nextFilteredProducts[filteredIndex] = updatedProduct;
      this.filteredCatalogProducts = nextFilteredProducts;
    }

    this.notifySelectionChange();
  }

  notifySelectionChange() {
    this.dispatchEvent(
      new CustomEvent('selectionchange', {
        detail: {
          selectedCount: this.selectedItemCount,
          isSaving: this.isSaving,
          hasInvalidSelection: this.hasInvalidSelectedStandalone || this.hasInvalidCustomItem,
          activeCatalogTab: this.activeCatalogTab,
          hasStandaloneSelection: this.selectedStandaloneCount > 0,
          hasCustomItemDraft: this.hasCustomItemDraft,
          isStandaloneReviewVisible: this.isStandaloneReviewVisible,
        },
      })
    );
  }

  clearSearchDebounce() {
    if (this.searchDebounceTimeout) {
      window.clearTimeout(this.searchDebounceTimeout);
      this.searchDebounceTimeout = undefined;
    }
  }

  applySearchTerm(searchTerm) {
    this.searchTerm = searchTerm;
    this.refreshFilteredProducts();
  }

  handleSearchChange(event) {
    const nextSearchTerm = event.target.value || '';
    this.searchInputTerm = nextSearchTerm;
    this.clearSearchDebounce();

    if (!this.normalizeSearchText(nextSearchTerm)) {
      this.applySearchTerm('');
      return;
    }

    this.searchDebounceTimeout = window.setTimeout(() => {
      this.applySearchTerm(nextSearchTerm);
      this.searchDebounceTimeout = undefined;
    }, SEARCH_DEBOUNCE_MS);
  }

  handleCatalogTabChange(event) {
    const nextTab = event.currentTarget.dataset.tab;
    this.activeCatalogTab = nextTab === 'custom' ? 'custom' : 'catalog';
    if (this.activeCatalogTab !== 'catalog') {
      this.isStandaloneReviewVisible = false;
    }
    this.notifySelectionChange();
  }

  resetCustomItemDraft() {
    this.activeCatalogTab = 'catalog';
    this.customItemName = DEFAULT_CUSTOM_PRODUCT_NAME;
    this.customItemDescription = '';
    this.customItemHierarchyLevel = 'l2';
    this.customItemHierarchyValue = '';
    this.customHierarchySelections = [];
    this.customItemQuantity = 1;
    this.customItemContractPeriod = null;
    this.customItemUnitPrice = '';
    this.customItemVendorCost = '';
    this.customItemMarkupPercent = '';
    this.customItemCostType = '';
    this.customItemUploadedFiles = [];
    this.customSectionState = {
      details: true,
      classification: true,
      commercials: true,
      files: true,
    };
    this.notifySelectionChange();
  }

  handleCustomItemFieldChange(event) {
    const fieldName = event.currentTarget.dataset.field;
    const fieldValue = event.target.value;

    switch (fieldName) {
      case 'name':
        this.customItemName = DEFAULT_CUSTOM_PRODUCT_NAME;
        break;
      case 'description':
        this.customItemDescription = fieldValue || '';
        break;
      case 'hierarchyLevel':
        this.customItemHierarchyLevel = this.availableCustomHierarchyFields.includes(
          (fieldValue || '').toLowerCase()
        )
          ? fieldValue.toLowerCase()
          : this.availableCustomHierarchyFields[this.availableCustomHierarchyFields.length - 1] || 'l2';
        this.customItemHierarchyValue = '';
        break;
      case 'hierarchyValue':
        this.customItemHierarchyValue = fieldValue || '';
        break;
      case 'quantity':
        this.customItemQuantity = this.normalizeQuantity(fieldValue);
        break;
      case 'contractPeriod':
        this.customItemContractPeriod = fieldValue;
        break;
      case 'unitPrice':
        this.customItemUnitPrice = fieldValue || '';
        break;
      case 'vendorCost':
        this.customItemVendorCost = fieldValue || '';
        break;
      case 'markupPercent':
        this.customItemMarkupPercent = fieldValue || '';
        break;
      case 'costType':
        this.customItemCostType = fieldValue || '';
        break;
      default:
        break;
    }

    this.notifySelectionChange();
  }

  handleCustomSectionNavigation(event) {
    event.preventDefault();
  }

  handleCustomSectionToggle(event) {
    const sectionName = event.currentTarget.dataset.section;
    if (!sectionName) {
      return;
    }

    this.customSectionState = {
      ...this.customSectionState,
      [sectionName]: true,
    };
    event.currentTarget.open = true;
  }

  handleAddCustomHierarchy() {
    if (this.addCustomHierarchyDisabled) {
      return;
    }

    const field = this.availableCustomHierarchyFields.includes(this.customItemHierarchyLevel)
      ? this.customItemHierarchyLevel
      : this.availableCustomHierarchyFields[this.availableCustomHierarchyFields.length - 1] || 'l2';
    const retainedSelections = this.customHierarchySelections.filter(
      (filter) => filter.field !== field
    );

    const resolvedHierarchyValue = this.resolveCustomHierarchyValue(
      field,
      this.customItemHierarchyValue
    );
    if (!resolvedHierarchyValue) {
      return;
    }

    this.customHierarchySelections = this.sortFiltersByHierarchy([
      ...retainedSelections,
      {
        id: `custom-${field}`,
        field,
        operator: 'contains',
        value: resolvedHierarchyValue,
      },
    ]);
    this.customItemHierarchyValue = '';
    this.notifySelectionChange();
  }

  handleRemoveCustomHierarchy(event) {
    const field = event.currentTarget.dataset.field;
    if (!field) {
      return;
    }

    this.customHierarchySelections = this.customHierarchySelections.filter(
      (filter) => filter.field !== field
    );
    this.ensureValidCustomHierarchyLevel();
    this.notifySelectionChange();
  }

  handleClearCustomHierarchy() {
    this.customHierarchySelections = [];
    this.customItemHierarchyLevel = 'l2';
    this.customItemHierarchyValue = '';
    this.notifySelectionChange();
  }

  getNextCustomHierarchyLevel(field) {
    const currentIndex = CUSTOM_HIERARCHY_LEVELS.indexOf(field);
    return currentIndex === -1 ? null : CUSTOM_HIERARCHY_LEVELS[currentIndex + 1] || null;
  }

  ensureValidCustomHierarchyLevel() {
    if (!this.availableCustomHierarchyFields.includes(this.customItemHierarchyLevel)) {
      this.customItemHierarchyLevel =
        this.availableCustomHierarchyFields[this.availableCustomHierarchyFields.length - 1] || 'l2';
      this.customItemHierarchyValue = '';
    }
  }

  handleCustomDecimalFieldBlur(event) {
    const fieldName = event.currentTarget.dataset.field;
    const formattedValue = this.formatDecimalForDisplay(event.target.value);

    switch (fieldName) {
      case 'unitPrice':
        this.customItemUnitPrice = formattedValue;
        break;
      case 'vendorCost':
        this.customItemVendorCost = formattedValue;
        break;
      case 'markupPercent':
        this.customItemMarkupPercent = formattedValue;
        break;
      default:
        return;
    }

    event.target.value = formattedValue;
    this.notifySelectionChange();
  }

  handleCustomItemUploadFinished(event) {
    const uploadedFiles = event.detail?.files || [];
    const filesById = new Map(this.customItemUploadedFiles.map((file) => [file.documentId, file]));

    uploadedFiles.forEach((file) => filesById.set(file.documentId, file));
    this.customItemUploadedFiles = Array.from(filesById.values());
    this.notifySelectionChange();
  }

  toggleFilterPanel() {
    this.isFilterPanelOpen = !this.isFilterPanelOpen;
  }

  closeFilterPanel() {
    this.isFilterPanelOpen = false;
  }

  handleDraftFilterFieldChange(event) {
    const nextField = event.target.value || 'l1';
    this.draftFilterField = this.availableFilterFields.includes(nextField)
      ? nextField
      : this.availableFilterFields[this.availableFilterFields.length - 1] || 'l1';
    this.draftFilterValue = '';
  }

  handleDraftFilterOperatorChange(event) {
    this.draftFilterOperator = event.target.value || 'contains';
    if (!this.showDraftFilterValueInput) {
      this.draftFilterValue = '';
    }
  }

  handleDraftFilterValueChange(event) {
    this.draftFilterValue = event.target.value || '';
  }

  handleDirectCustomHierarchyChange(event) {
    const field = event.target.dataset.field;
    if (!field) {
      return;
    }

    const value = (event.target.value || '').trim();
    const retainedSelections = this.customHierarchySelections.filter(
      (filter) => filter.field !== field
    );

    this.customHierarchySelections = value
      ? this.sortFiltersByHierarchy([
          ...retainedSelections,
          {
            id: `custom-${field}`,
            field,
            operator: 'equals',
            value,
          },
        ])
      : this.sortFiltersByHierarchy(retainedSelections);

    this.notifySelectionChange();
  }

  handleInlineHierarchyFilterChange(event) {
    const field = event.target.dataset.field;
    if (!field) {
      return;
    }

    const value = (event.target.value || '').trim();
    const fieldsToReset = new Set([field, ...this.getDescendantHierarchyLevels(field)]);
    const retainedFilters = this.activeFilters.filter((filter) => !fieldsToReset.has(filter.field));

    if (value) {
      retainedFilters.push({
        id: `inline-${field}`,
        field,
        operator: 'equals',
        value,
      });
    }

    this.activeFilters = this.sortFiltersByHierarchy(retainedFilters);
    this.refreshFilteredProducts();
  }

  handleApplyFilter() {
    if (this.applyFilterDisabled) {
      return;
    }

    const field = this.availableFilterFields.includes(this.draftFilterField)
      ? this.draftFilterField
      : this.availableFilterFields[this.availableFilterFields.length - 1] || 'l1';
    const descendantFields = new Set(this.getDescendantHierarchyLevels(field));
    const existingFilter = this.activeFilters.find((filter) => filter.field === field);
    if (!existingFilter) {
      this.filterSequence += 1;
    }

    const nextFilter = {
      id: existingFilter?.id || `filter-${this.filterSequence}`,
      field,
      operator: 'contains',
      value: this.draftFilterValue.trim(),
    };
    const retainedFilters = this.activeFilters.filter(
      (filter) => filter.field !== field && !descendantFields.has(filter.field)
    );

    this.activeFilters = this.sortFiltersByHierarchy([...retainedFilters, nextFilter]);
    this.draftFilterField = field;
    this.draftFilterValue = '';
    this.isFilterPanelOpen = false;
    this.refreshFilteredProducts();
    this.ensureValidDraftFilterField();
  }

  handleRemoveFilter(event) {
    const filterId = event.currentTarget.dataset.filterId;
    const filterToRemove = this.activeFilters.find((filter) => filter.id === filterId);
    if (!filterToRemove) {
      return;
    }

    const fieldsToRemove = new Set([
      filterToRemove.field,
      ...this.getDescendantHierarchyLevels(filterToRemove.field),
    ]);
    this.activeFilters = this.activeFilters.filter((filter) => !fieldsToRemove.has(filter.field));
    this.refreshFilteredProducts();
    this.ensureValidDraftFilterField();
  }

  handleClearFilters() {
    this.activeFilters = [];
    this.draftFilterField = 'l1';
    this.draftFilterValue = '';
    this.refreshFilteredProducts();
  }

  formatFilterSummary(filter) {
    const fieldLabel = this.getHierarchyFieldLabel(filter.field);
    return `${fieldLabel} ${filter.value}`;
  }

  handlePreviousPage() {
    if (this.hasPreviousPage) {
      this.currentPage = this.normalizedCurrentPage - 1;
    }
  }

  handleNextPage() {
    if (this.hasNextPage) {
      this.currentPage = this.normalizedCurrentPage + 1;
    }
  }

  handleDecreaseQuantity(event) {
    const productId = event.currentTarget.dataset.productId;
    const product = this.products.find((entry) => entry.id === productId);
    if (!product) {
      return;
    }

    this.updateProduct(productId, { quantity: Math.max(1, product.quantity - 1) });
  }

  handleIncreaseQuantity(event) {
    const productId = event.currentTarget.dataset.productId;
    const product = this.products.find((entry) => entry.id === productId);
    if (!product) {
      return;
    }

    this.updateProduct(productId, { quantity: product.quantity + 1 });
  }

  handleQuantityChange(event) {
    const productId = event.currentTarget.dataset.productId;
    const product = this.products.find((entry) => entry.id === productId);
    if (!product || !product.isStandalone) {
      return;
    }

    const rawQuantity = event.target.value;
    if (rawQuantity === '') {
      return;
    }

    this.updateProduct(productId, { quantity: this.normalizeQuantity(rawQuantity) });
  }

  stopQuantityInputClick(event) {
    event.stopPropagation();
  }

  handleTermChange(event) {
    const productId = event.currentTarget.dataset.productId;
    const product = this.products.find((entry) => entry.id === productId);

    if (!product || !product.isStandalone) {
      return;
    }

    this.updateProduct(productId, { contractPeriod: event.target.value });
  }

  handleDataCenterChange(event) {
    const productId = event.currentTarget.dataset.productId;
    const product = this.products.find((entry) => entry.id === productId);

    if (!product || !product.isStandalone) {
      return;
    }

    this.updateProduct(productId, { dataCenter: event.target.value });
  }

  handleSelectionChange(event) {
    const productId = event.currentTarget.dataset.productId;
    const product = this.products.find((entry) => entry.id === productId);

    if (!product || !product.isStandalone) {
      return;
    }

    this.updateProduct(productId, { isSelected: event.currentTarget.checked });
    if (!event.currentTarget.checked && this.selectedStandaloneCount <= 1) {
      this.isStandaloneReviewVisible = false;
    }
    this.notifySelectionChange();
  }

  handleRemoveStandaloneReviewItem(event) {
    const productId = event.currentTarget.dataset.productId;
    if (!productId) {
      return;
    }

    this.updateProduct(productId, { isSelected: false });
    if (this.selectedStandaloneCount === 0) {
      this.isStandaloneReviewVisible = false;
      this.notifySelectionChange();
    }
  }

  @api
  reviewSelection() {
    const invalidProduct = this.selectedStandaloneProducts.find(
      (product) => !this.hasValidContractPeriod(product.contractPeriod)
    );
    const missingDataCenterProduct = this.selectedStandaloneProducts.find(
      (product) => product.showDataCenterInput && !product.dataCenter
    );

    if (!this.selectedStandaloneCount) {
      this.dispatchEvent(
        new ShowToastEvent({
          title: 'Error',
          message: 'Select at least one standalone product before review.',
          variant: 'error',
        })
      );
      return false;
    }

    if (invalidProduct) {
      this.dispatchEvent(
        new ShowToastEvent({
          title: 'Error',
          message: `Enter a term in months for ${invalidProduct.name} before review.`,
          variant: 'error',
        })
      );
      return false;
    }

    if (missingDataCenterProduct) {
      this.dispatchEvent(
        new ShowToastEvent({
          title: 'Error',
          message: 'Add a data center before review.',
          variant: 'error',
        })
      );
      return false;
    }

    this.activeCatalogTab = 'catalog';
    this.isStandaloneReviewVisible = true;
    this.notifySelectionChange();
    return true;
  }

  @api
  hideReview() {
    this.isStandaloneReviewVisible = false;
    this.notifySelectionChange();
  }

  handleSettingsClick(event) {
    event.stopPropagation();

    const productId = event.currentTarget.dataset.productId;
    const product = this.products.find((entry) => entry.id === productId);

    if (!product || product.productType !== 'Bundle') {
      return;
    }

    this.dispatchEvent(
      new CustomEvent('showconfiguration', {
        detail: {
          productId: product.id,
          productName: product.name,
          productType: product.productType,
          quantity: product.quantity,
        },
      })
    );
  }

  handleProductCardClick(event) {
    const productId = event.currentTarget.dataset.productId;
    const product = this.products.find((entry) => entry.id === productId);

    if (!product || !product.isBundle) {
      return;
    }

    this.dispatchEvent(
      new CustomEvent('showconfiguration', {
        detail: {
          productId: product.id,
          productName: product.name,
          productType: product.productType,
          quantity: product.quantity,
        },
      })
    );
  }

  openInitialBundleContext() {
    if (this.hasOpenedInitialBundle || (!this.initialBundleProductId && !this.initialBundleProductName)) {
      return;
    }

    this.hasOpenedInitialBundle = true;
    const product = this.findInitialBundleProduct();
    const productId = product?.id || this.initialBundleProductId;

    if (!productId) {
      return;
    }

    this.dispatchEvent(
      new CustomEvent('showconfiguration', {
        detail: {
          productId,
          productName: product?.name || this.initialBundleProductName,
          productType: product?.productType || 'Bundle',
          quantity: product?.quantity || 1,
        },
      })
    );
  }

  findInitialBundleProduct() {
    if (this.initialBundleProductId) {
      const productById = this.products.find(
        (product) => product.isBundle && product.id === this.initialBundleProductId
      );
      if (productById) {
        return productById;
      }
    }

    const normalizedInitialName = this.normalizeSearchText(this.initialBundleProductName).replace(
      /^#\s*/,
      ''
    );
    if (!normalizedInitialName) {
      return null;
    }

    return this.products.find(
      (product) =>
        product.isBundle &&
        this.normalizeSearchText(product.name).replace(/^#\s*/, '') === normalizedInitialName
    );
  }

  @api
  saveSelection() {
    if (!this.recordId) {
      this.dispatchEvent(
        new ShowToastEvent({
          title: 'Error',
          message: 'Quote record was not found.',
          variant: 'error',
        })
      );
      return Promise.resolve(false);
    }

    const invalidProduct = this.selectedStandaloneProducts.find(
      (product) => !this.hasValidContractPeriod(product.contractPeriod)
    );
    const missingDataCenterProduct = this.selectedStandaloneProducts.find(
      (product) => product.showDataCenterInput && !product.dataCenter
    );

    if (invalidProduct) {
      this.dispatchEvent(
        new ShowToastEvent({
          title: 'Error',
          message: `Enter a term in months for ${invalidProduct.name} before saving.`,
          variant: 'error',
        })
      );
      return Promise.resolve(false);
    }

    if (missingDataCenterProduct) {
      this.dispatchEvent(
        new ShowToastEvent({
          title: 'Error',
          message: 'Add a data center before saving.',
          variant: 'error',
        })
      );
      return Promise.resolve(false);
    }

    if (this.hasInvalidCustomItem) {
      this.dispatchEvent(
        new ShowToastEvent({
          title: 'Error',
          message:
            'Complete the required custom line item fields before saving.',
          variant: 'error',
        })
      );
      return Promise.resolve(false);
    }

    const items = this.selectedStandaloneProducts.map((product) => ({
      productId: product.id,
      quantity: product.quantity,
      contractPeriod: product.contractPeriod,
      dataCenter: product.dataCenter,
    }));

    if (this.hasCustomItemDraft) {
      const customHierarchySelectionsForSave = this.buildCustomHierarchySelectionsForSave();
      items.push({
        isCustom: true,
        customName: this.customItemName.trim(),
        description: this.customItemDescription.trim(),
        customHierarchyLevel: this.getCustomHierarchyLevelForSave(customHierarchySelectionsForSave),
        customHierarchyValue: this.getCustomHierarchyPathValue(customHierarchySelectionsForSave),
        customL2Value: this.getCustomHierarchySelectionValue('l2', customHierarchySelectionsForSave),
        customL3Value: this.getCustomHierarchySelectionValue('l3', customHierarchySelectionsForSave),
        customL4Value: this.getCustomHierarchySelectionValue('l4', customHierarchySelectionsForSave),
        quantity: this.normalizeQuantity(this.customItemQuantity),
        contractPeriod: this.normalizeContractPeriod(this.customItemContractPeriod),
        unitPrice: this.customItemCalculatedSalesPrice,
        vendorCost: this.normalizeDecimal(this.customItemVendorCost),
        markupPercent: this.normalizeDecimal(this.customItemMarkupPercent),
        costType: this.customItemCostType.trim(),
        hasSupportingDocument: this.hasUploadedCustomFiles,
      });
    }

    if (!items.length) {
      this.dispatchEvent(
        new ShowToastEvent({
          title: 'Error',
          message: 'Select at least one standalone product or add a custom line item to save.',
          variant: 'error',
        })
      );
      return Promise.resolve(false);
    }

    this.isSaving = true;
    this.notifySelectionChange();

    return createQuoteLineItems({
      quoteId: this.recordId,
      items,
    })
      .then(() => {
        const savedCount = items.length;
        this.products = this.products.map((product) =>
          product.isSelected
            ? this.normalizeProduct(product, {
                ...product,
                isSelected: false,
                contractPeriod: null,
                dataCenter: this.getDefaultDataCenter(product.dataCenterOptions || []),
                quantity: 1,
              })
            : product
        );
        this.resetCustomItemDraft();
        this.isStandaloneReviewVisible = false;
        this.refreshFilteredProducts({ resetPage: false });

          this.dispatchEvent(
            new ShowToastEvent({
              title: 'Success',
              message: `${savedCount} item${savedCount === 1 ? '' : 's'} added to the quote`,
              variant: 'success',
            })
          );
          this.dispatchEvent(new RefreshEvent());

          if (this.recordId) {
            window.dispatchEvent(
              new CustomEvent(BROWSE_CATALOG_REFRESH_EVENT, {
                detail: { recordId: this.recordId }
              })
            );
          }

          this.dispatchEvent(
            new CustomEvent('quotesaved', {
              detail: {
                savedCount,
            },
            bubbles: true,
            composed: true,
          })
        );

        return true;
      })
      .catch((error) => {
        const message = error?.body?.message || error?.message || 'Failed to save products.';
        this.dispatchEvent(
          new ShowToastEvent({
            title: 'Error',
            message,
            variant: 'error',
          })
        );

        return false;
      })
      .finally(() => {
        this.isSaving = false;
        this.notifySelectionChange();
      });
  }
}