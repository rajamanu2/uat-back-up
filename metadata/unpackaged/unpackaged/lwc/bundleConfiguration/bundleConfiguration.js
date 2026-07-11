import { LightningElement, api, track } from 'lwc';
import getBundleConfiguration from '@salesforce/apex/BrowseCatalogController.getBundleConfiguration';
import createQuoteLineItems from '@salesforce/apex/BundleProductController.createQuoteLineItems';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';

const GROUP_SEARCH_DEBOUNCE_MS = 150;
const DATA_CENTER_SOURCE_GROUP_TOKENS = ['cabinets'];
const DATA_CENTER_DEPENDENT_GROUP_TOKENS = ['kva'];
const REQUIRED_RULES_BY_BUNDLE = {
  colocation: {
    groupRequirements: [
      { label: 'Cabinets', tokens: ['cabinets'] },
      { label: 'kVA', tokens: ['kva'] },
      { label: 'Power Circuit', tokens: ['powercircuit'] }
    ]
  },
  vpc: {
    groupRequirements: [
      { label: 'Managed Backup', tokens: ['managedbackup'] },
      { label: 'Professional Services', tokens: ['professionalservices'] }
    ]
  }
};

export default class BundleConfiguration extends LightningElement {
  pageSize = 10;
  @api recordId;
  @api bundleProductName;
  @track bundleConfig;
  @track selectedItems = {};
  @track isLoading = false;
  @track isSaving = false;
  @track error;
  @track activeGroupId;
  @track currentPage = 1;
  @track groupSearchTerm = '';
  @track currentStep = 'select';
  @track collapsedReviewGroups = {};
  @track groupDataCenterSelections = {};
  @track openDataCenterGroupId = null;
  bundleProductIdInternal;
  groupSearchDebounceTimeout;

  @api
  get bundleProductId() {
    return this.bundleProductIdInternal;
  }

  set bundleProductId(value) {
    if (value === this.bundleProductIdInternal) {
      return;
    }

    this.bundleProductIdInternal = value;
    this.bundleConfig = undefined;
    this.selectedItems = {};
    this.error = null;
    this.currentPage = 1;
    this.groupSearchTerm = '';
    this.currentStep = 'select';
    this.collapsedReviewGroups = {};
    this.groupDataCenterSelections = {};
    this.openDataCenterGroupId = null;
    this.clearGroupSearchDebounce();

    if (value) {
      this.loadBundleConfiguration();
    }
  }

  disconnectedCallback() {
    this.clearGroupSearchDebounce();
  }

  get groupTabs() {
    return this.getOrderedBundleGroups(this.bundleGroups).map((group) => {
      const isRequiredTab = this.isRequiredGroupTab(group);
      const filteredCount = this.getDataCenterFilteredItems(group).length;
      return {
        ...group,
        isRequiredTab,
        itemCountLabel: `${filteredCount} product${filteredCount === 1 ? '' : 's'}`,
        tabClass: [
          'group-tab',
          group.id === this.activeGroupId ? 'is-active' : '',
          isRequiredTab ? 'group-tab--required' : ''
        ].filter(Boolean).join(' ')
      };
    });
  }

  get isSelectionStep() {
    return this.currentStep === 'select';
  }

  get isReviewStep() {
    return this.currentStep === 'review';
  }

  get activeGroup() {
    if (!this.bundleGroups.length) {
      return null;
    }

    const activeGroup =
      this.bundleGroups.find((group) => group.id === this.activeGroupId) ||
      this.bundleGroups[0];

    const searchKey = this.groupSearchTerm.trim().toLowerCase();
    const dataCenterFilteredItems = this.getDataCenterFilteredItems(activeGroup);
    const filteredItems = !searchKey
      ? dataCenterFilteredItems
      : dataCenterFilteredItems.filter((item) =>
          item.childProductName.toLowerCase().includes(searchKey)
        );
    const totalItems = filteredItems.length;
    const totalPages = Math.max(1, Math.ceil(totalItems / this.pageSize));
    const safePage = Math.min(this.currentPage, totalPages);
    const startIndex = (safePage - 1) * this.pageSize;
    const endIndex = startIndex + this.pageSize;

    const dataCenterOptions = this.getGroupDataCenterOptions(activeGroup);
    const selectedDataCenter = this.groupDataCenterSelections[activeGroup.id] || '';

    return {
      ...activeGroup,
      dataCenterOptions,
      dataCenterMenuOptions: dataCenterOptions.filter((option) => option.value),
      selectedDataCenter,
      selectedDataCenterLabel: selectedDataCenter || 'Select Data Center',
      dataCenterValueClass: selectedDataCenter
        ? 'data-center-selected-value'
        : 'data-center-selected-value is-placeholder',
      isDataCenterMenuOpen: this.openDataCenterGroupId === activeGroup.id,
      hasDataCenterSelector: this.shouldShowGroupDataCenterSelector(activeGroup),
      showCabinetsValidationText: this.shouldShowCabinetsValidationText(activeGroup),
      visibleItems: filteredItems.slice(startIndex, endIndex).map((item) => ({
        ...item,
        unitLabel: 'Each',
        itemRowClass: item.isSelected ? 'item-row item-row--selected' : 'item-row'
      })),
      totalItems,
      currentPage: safePage,
      totalPages,
      rangeStart: totalItems ? startIndex + 1 : 0,
      rangeEnd: Math.min(endIndex, totalItems),
      hasVisibleItems: totalItems > 0,
      emptyStateMessage: searchKey
        ? 'No matching products were found in this group.'
        : this.getDependentGroupSelectedDataCenter(activeGroup)
          ? `No products are configured for ${this.getDependentGroupSelectedDataCenter(activeGroup)} in this group yet.`
        : 'No products are configured for this group yet.'
    };
  }

  get hasBundleGroups() {
    return this.bundleGroups.length > 0;
  }

  get bundleGroups() {
    return this.bundleConfig?.groups || [];
  }

  get showCabinetsFooterValidationText() {
    const activeGroupName = this.bundleGroups.find((group) => group.id === this.activeGroupId)?.groupName;
    return (
      this.currentStep === 'select' &&
      this.normalizeRequirementText(activeGroupName) === 'cabinets'
    );
  }

  get cabinetsFooterValidationText() {
    if (!this.showCabinetsFooterValidationText) {
      return '';
    }

    return this.groupDataCenterSelections[this.activeGroupId]
      ? 'Select mandatory products and add term.'
      : 'Select a data center for Cabinets.';
  }

  get selectedReviewGroups() {
    return this.bundleGroups
      .map((group) => {
        const selectedGroupItems = group.items.filter((item) => item.isSelected);
        return {
          ...group,
          isCollapsed: Boolean(this.collapsedReviewGroups[group.id]),
          toggleLabel: this.collapsedReviewGroups[group.id] ? '+' : '-',
          selectedCountLabel: `${selectedGroupItems.length} selected`,
          selectedItems: selectedGroupItems.map((item) => ({
            ...item,
            groupId: group.id,
            reviewQuantityLabel: this.getReviewQuantityLabel({ ...item, groupId: group.id }),
            removeLabel: `Remove ${item.childProductName}`
          }))
        };
      })
      .filter((group) => group.selectedItems.length > 0);
  }

  get hasReviewGroups() {
    return this.selectedReviewGroups.length > 0;
  }

  get selectedBundleEntries() {
    return Object.keys(this.selectedItems).flatMap((groupId) =>
      Object.keys(this.selectedItems[groupId] || {})
        .map((itemId) => this.selectedItems[groupId][itemId])
        .filter((selectedItem) => selectedItem?.selected)
    );
  }

  get hasInvalidSelectedTerms() {
    return this.selectedBundleEntries.some(
      (selectedItem) => !this.hasValidContractPeriod(selectedItem.contractPeriod)
    );
  }

  get hasMissingDataCenterSelections() {
    return this.selectedBundleEntries.some((selectedItem) =>
      this.requiresDataCenter(selectedItem) && !this.resolveSelectedDataCenter(selectedItem)
    );
  }

  get missingRequiredGroups() {
    const rule = REQUIRED_RULES_BY_BUNDLE[this.requiredBundleKey];

    if (!rule) {
      return [];
    }

    const missingLabels = [
      ...this.getMissingRequiredGroups(rule.groupRequirements || []),
      ...this.getMissingRequiredGroupProducts(rule.groupProductRequirements || []),
      ...this.getMissingRequiredProducts(rule.productRequirements || [])
    ];

    return this.getMissingRequiredTabNames(rule, missingLabels).map((label) => ({
      groupName: label
    }));
  }

  get hasMissingRequiredGroups() {
    return this.missingRequiredGroups.length > 0;
  }

  get missingRequiredGroupNames() {
    return this.missingRequiredGroups.map((group) => group.groupName).join(', ');
  }

  get requiredBundleKey() {
    const namesToCheck = [
      this.bundleProductName,
      this.bundleConfig?.productName
    ].map((name) => this.normalizeRequirementText(name));

    if (namesToCheck.some((name) => name.includes('colocation'))) {
      return 'colocation';
    }

    return namesToCheck.some((name) => name.includes('vpc')) ? 'vpc' : null;
  }

  getMissingRequiredGroups(requirements) {
    return requirements
      .filter((requirement) =>
        !this.bundleGroups.some((group) => {
          const groupName = this.normalizeRequirementText(group.groupName);
          if (!requirement.tokens.includes(groupName)) {
            return false;
          }

          return group.items.some((item) => item.isSelected);
        })
      )
      .map((requirement) => requirement.label);
  }

  getMissingRequiredGroupProducts(requirements) {
    return requirements
      .filter((requirement) =>
        !this.bundleGroups.some((group) => {
          const groupName = this.normalizeRequirementText(group.groupName);
          if (!requirement.groupTokens.includes(groupName)) {
            return false;
          }

          return group.items.some((item) => {
            if (!item.isSelected) {
              return false;
            }

            const productName = this.normalizeRequirementText(item.productName);
            const matchesInclude =
              !requirement.productTokens?.length ||
              requirement.productTokens.some((token) => productName.includes(token));
            const matchesExclude =
              requirement.excludeProductTokens?.some((token) => productName.includes(token));
            return matchesInclude && !matchesExclude;
          });
        })
      )
      .map((requirement) => requirement.label);
  }

  getMissingRequiredProducts(requirements) {
    const selectedProductNames = this.selectedBundleEntries.map((item) =>
      this.normalizeRequirementText(item.productName)
    );

    return requirements
      .filter((requirement) =>
        !selectedProductNames.some((productName) =>
          requirement.tokens.some((token) => productName.includes(token))
        )
      )
      .map((requirement) => requirement.label);
  }

  getMissingRequiredTabNames(rule, missingLabels) {
    const missingLabelSet = new Set(missingLabels || []);
    const tabNames = [];

    (rule.groupRequirements || []).forEach((requirement) => {
      if (missingLabelSet.has(requirement.label)) {
        this.addMatchingGroupNames(tabNames, requirement.tokens || []);
      }
    });

    (rule.groupProductRequirements || []).forEach((requirement) => {
      if (missingLabelSet.has(requirement.label)) {
        this.addMatchingGroupNames(tabNames, requirement.groupTokens || []);
      }
    });

    return tabNames.length
      ? tabNames
      : [...missingLabelSet];
  }

  addMatchingGroupNames(tabNames, tokens) {
    this.bundleGroups.forEach((group) => {
      const groupName = this.normalizeRequirementText(group.groupName);
      if (tokens.includes(groupName) && !tabNames.includes(group.groupName)) {
        tabNames.push(group.groupName);
      }
    });
  }

  get totalSelectedQuantity() {
    return this.selectedReviewGroups.reduce(
      (total, group) =>
        total +
        group.selectedItems.reduce((groupTotal, item) => groupTotal + (item.quantity || 0), 0),
      0
    );
  }

  get reviewSummaryGroups() {
    return this.selectedReviewGroups.map((group) => ({
      ...group,
      quantityTotal: group.selectedItems.reduce((total, item) => total + (item.quantity || 0), 0),
      quantityLabel: `${group.selectedItems.reduce((total, item) => total + (item.quantity || 0), 0)} Each`
    }));
  }

  get reviewButtonDisabled() {
    return (
      this.isSaving ||
      !this.selectedBundleItems.length ||
      this.hasInvalidSelectedTerms ||
      this.hasMissingDataCenterSelections
    );
  }

  get reviewButtonLabel() {
    if (this.selectedBundleItems.length && this.hasMissingRequiredGroups) {
      return 'Select Required Groups';
    }

    if (this.selectedBundleItems.length && this.hasInvalidSelectedTerms) {
      return 'Enter Term to Review';
    }

    if (this.selectedBundleItems.length && this.hasMissingDataCenterSelections) {
      return 'Select Data Center';
    }

    return this.selectedBundleItems.length
      ? `Review ${this.selectedBundleItems.length} Selected`
      : 'Review Selected';
  }

  normalizeContractPeriod(value) {
    if (value === null || value === undefined || value === '') {
      return null;
    }

    const contractPeriod = parseInt(value, 10);
    return Number.isNaN(contractPeriod) || contractPeriod < 1 ? null : contractPeriod;
  }

  normalizeQuantity(value) {
    const quantity = parseInt(value, 10);
    return Number.isNaN(quantity) || quantity < 1 ? 1 : quantity;
  }

  hasValidContractPeriod(value) {
    return this.normalizeContractPeriod(value) !== null;
  }

  normalizeRequirementText(value) {
    return String(value || '').toLowerCase().replace(/[^a-z0-9]/g, '');
  }

  normalizeDataCenterCode(value) {
    return this.normalizeRequirementText(value);
  }

  isDataCenterSourceGroup(group) {
    const groupName = this.normalizeRequirementText(group?.groupName);
    return DATA_CENTER_SOURCE_GROUP_TOKENS.includes(groupName);
  }

  isDataCenterDependentGroup(group) {
    const groupName = this.normalizeRequirementText(group?.groupName);
    return DATA_CENTER_DEPENDENT_GROUP_TOKENS.includes(groupName);
  }

  getSelectedSourceDataCenter() {
    const sourceGroup = this.bundleGroups.find((group) => this.isDataCenterSourceGroup(group));
    return sourceGroup ? this.groupDataCenterSelections[sourceGroup.id] || '' : '';
  }

  getSourceDataCenterCodes() {
    const sourceGroup = this.bundleGroups.find((group) => this.isDataCenterSourceGroup(group));
    return this.getGroupDataCenterOptions(sourceGroup)
      .map((option) => this.normalizeDataCenterCode(option.value))
      .filter(Boolean);
  }

  getDependentGroupSelectedDataCenter(group) {
    return this.isDataCenterDependentGroup(group) ? this.getSelectedSourceDataCenter() : '';
  }

  itemMatchesDataCenter(item, dataCenter) {
    if (!dataCenter) {
      return true;
    }

    const selectedDataCenter = this.normalizeDataCenterCode(dataCenter);
    const allowedDataCenters = (item.allowedDataCenterOptions || []).map((option) =>
      this.normalizeDataCenterCode(option)
    );
    const productName = this.normalizeDataCenterCode(
      item.childProductName || item.productName
    );
    const productNameDataCenters = this.getSourceDataCenterCodes().filter((option) =>
      productName.includes(option)
    );

    if (productNameDataCenters.length) {
      return productNameDataCenters.includes(selectedDataCenter);
    }

    return (
      allowedDataCenters.includes(selectedDataCenter) ||
      productName.includes(selectedDataCenter)
    );
  }

  getDataCenterFilteredItems(group) {
    const selectedDataCenter = this.getDependentGroupSelectedDataCenter(group);
    return (group?.items || []).filter((item) =>
      this.itemMatchesDataCenter(item, selectedDataCenter)
    );
  }

  parseDataCenterOptions(value) {
    if (!value) {
      return [];
    }

    return String(value)
      .split(/[;,]/)
      .map((entry) => entry.trim())
      .filter(Boolean)
      .filter((entry, index, entries) => entries.indexOf(entry) === index);
  }

  getGroupDataCenterOptions(group) {
    const itemsWithOptions = (group?.items || []).filter(
      (item) => item.allowedDataCenterOptions?.length
    );

    if (
      !itemsWithOptions.length ||
      !itemsWithOptions.some((item) => item.allowedDataCenterOptions.length > 1)
    ) {
      return [];
    }

    const commonOptions = itemsWithOptions.reduce((common, item, index) => {
      if (index === 0) {
        return [...item.allowedDataCenterOptions];
      }

      return common.filter((option) => item.allowedDataCenterOptions.includes(option));
    }, []);
    const optionsToShow = commonOptions.length
      ? commonOptions
      : itemsWithOptions
          .flatMap((item) => item.allowedDataCenterOptions)
          .filter((entry, index, entries) => entries.indexOf(entry) === index);

    return [
      { label: 'Select Data Center', value: '' },
      ...optionsToShow.map((value) => ({ label: value, value }))
    ];
  }

  shouldShowGroupDataCenterSelector(group) {
    return this.isDataCenterSourceGroup(group) && this.getGroupDataCenterOptions(group).length > 1;
  }

  shouldShowCabinetsValidationText(group) {
    return this.normalizeRequirementText(group?.groupName) === 'cabinets';
  }

  requiresDataCenter(selectedItem) {
    const selectedGroup = this.bundleGroups.find((group) => group.id === selectedItem.groupId);
    return (
      (this.isDataCenterSourceGroup(selectedGroup) ||
        this.isDataCenterDependentGroup(selectedGroup)) &&
      selectedItem.allowedDataCenterOptions?.length > 0
    );
  }

  resolveSelectedDataCenter(selectedItem) {
    const allowedOptions = selectedItem.allowedDataCenterOptions || [];
    const selectedGroup = this.bundleGroups.find((group) => group.id === selectedItem.groupId);

    if (
      !allowedOptions.length ||
      (!this.isDataCenterSourceGroup(selectedGroup) &&
        !this.isDataCenterDependentGroup(selectedGroup))
    ) {
      return null;
    }

    if (allowedOptions.length === 1) {
      return allowedOptions[0];
    }

    const selectedDataCenter = this.isDataCenterSourceGroup(selectedGroup)
      ? this.groupDataCenterSelections[selectedItem.groupId]
      : this.isDataCenterDependentGroup(selectedGroup)
        ? this.getSelectedSourceDataCenter()
        : '';
    return allowedOptions.includes(selectedDataCenter) ? selectedDataCenter : null;
  }

  getReviewQuantityLabel(item) {
    const dataCenter = this.resolveSelectedDataCenter(item);
    const dataCenterLabel = dataCenter ? ` | DC ${dataCenter}` : '';
    return (
      `Qty ${item.quantity} | Term ${item.contractPeriod} ` +
      `Month${item.contractPeriod === 1 ? '' : 's'}${dataCenterLabel}`
    );
  }

  getRequiredGroupTokens() {
    const rule = REQUIRED_RULES_BY_BUNDLE[this.requiredBundleKey];
    const requiredTokens = [];

    (rule?.groupRequirements || []).forEach((requirement) => {
      (requirement.tokens || []).forEach((token) => {
        if (!requiredTokens.includes(token)) {
          requiredTokens.push(token);
        }
      });
    });

    (rule?.groupProductRequirements || []).forEach((requirement) => {
      (requirement.groupTokens || []).forEach((token) => {
        if (!requiredTokens.includes(token)) {
          requiredTokens.push(token);
        }
      });
    });

    return requiredTokens;
  }

  isRequiredGroupTab(group) {
    const groupName = this.normalizeRequirementText(group?.groupName);
    return this.getRequiredGroupTokens().includes(groupName);
  }

  getOrderedBundleGroups(groups) {
    return (groups || [])
      .map((group, originalIndex) => ({ group, originalIndex }))
      .sort((left, right) => {
        const leftRequired = this.isRequiredGroupTab(left.group);
        const rightRequired = this.isRequiredGroupTab(right.group);

        if (leftRequired !== rightRequired) {
          return leftRequired ? -1 : 1;
        }

        return left.originalIndex - right.originalIndex;
      })
      .map((entry) => entry.group);
  }

  getInitialActiveGroupId(groups) {
    return this.getOrderedBundleGroups(groups)[0]?.id || null;
  }

  loadBundleConfiguration() {
    if (!this.bundleProductIdInternal) {
      this.error = 'Bundle product ID is required';
      return;
    }

    this.isLoading = true;
    this.error = null;

    getBundleConfiguration({ bundleProductId: this.bundleProductIdInternal })
      .then((result) => {
        const mutableResult = result ? this.prepareBundleConfiguration(result) : undefined;
        this.bundleConfig = mutableResult;
        this.activeGroupId = this.getInitialActiveGroupId(mutableResult?.groups || []);
        this.currentPage = 1;
        this.initializeSelectedItems();
        this.isLoading = false;
      })
      .catch((error) => {
        this.error = error.body?.message || 'Error loading bundle configuration';
        this.isLoading = false;
        this.dispatchEvent(
          new ShowToastEvent({
            title: 'Error',
            message: this.error,
            variant: 'error'
          })
        );
      });
  }

  prepareBundleConfiguration(result) {
    const mutableResult = JSON.parse(JSON.stringify(result));
    mutableResult.groups = (mutableResult.groups || []).map((group) => {
      const items = (group.items || []).map((item) => ({
        ...item,
        allowedDataCenterOptions: this.parseDataCenterOptions(item.allowedDataCenters),
        dataCenter: null,
        quantity: item.defaultQuantity || 1,
        contractPeriod: null,
        isSelected: false,
        isDisabled: true
      }));

      return {
        ...group,
        items,
        hasItems: items.length > 0,
        itemCountLabel: `${items.length} product${items.length === 1 ? '' : 's'}`
      };
    });

    return mutableResult;
  }

  initializeSelectedItems() {
    if (!this.bundleConfig || !this.bundleConfig.groups) {
      return;
    }

    this.bundleConfig.groups.forEach((group) => {
      if (!this.selectedItems[group.id]) {
        this.selectedItems[group.id] = {};
      }

      if (!group.items || !group.items.length) {
        return;
      }
    });

    // Update UI reactivity
    this.bundleConfig = { ...this.bundleConfig };
  }

  handleGroupTabClick(event) {
    const groupId = event.currentTarget.dataset.groupId;
    this.activeGroupId = groupId;
    this.currentPage = 1;
    this.groupSearchTerm = '';
    this.openDataCenterGroupId = null;
    this.clearGroupSearchDebounce();
  }

  handleGroupSearchChange(event) {
    const nextSearchTerm = event.target.value || '';
    this.clearGroupSearchDebounce();
    this.groupSearchDebounceTimeout = setTimeout(() => {
      this.groupSearchTerm = nextSearchTerm;
      this.currentPage = 1;
    }, GROUP_SEARCH_DEBOUNCE_MS);
  }

  handleGroupDataCenterChange(event) {
    const groupId = event.currentTarget.dataset.groupId;
    this.groupDataCenterSelections = {
      ...this.groupDataCenterSelections,
      [groupId]: event.currentTarget.value
    };
    this.syncSelectedGroupDataCenters(groupId);
    this.syncDependentGroupDataCenters(groupId);
  }

  handleToggleDataCenterMenu(event) {
    const groupId = event.currentTarget.dataset.groupId;
    this.openDataCenterGroupId = this.openDataCenterGroupId === groupId ? null : groupId;
  }

  handleGroupDataCenterSelect(event) {
    const { groupId, value } = event.currentTarget.dataset;
    this.groupDataCenterSelections = {
      ...this.groupDataCenterSelections,
      [groupId]: value
    };
    this.openDataCenterGroupId = null;
    this.syncSelectedGroupDataCenters(groupId);
    this.syncDependentGroupDataCenters(groupId);
  }

  syncSelectedGroupDataCenters(groupId) {
    const group = this.bundleConfig?.groups?.find((entry) => entry.id === groupId);

    if (!group) {
      return;
    }

    group.items.forEach((item) => {
      if (this.selectedItems[groupId]?.[item.id]) {
        this.selectedItems[groupId][item.id].dataCenter =
          this.resolveSelectedDataCenter(this.selectedItems[groupId][item.id]);
      }
    });

    this.bundleConfig = { ...this.bundleConfig };
  }

  syncDependentGroupDataCenters(sourceGroupId) {
    const sourceGroup = this.bundleGroups.find((entry) => entry.id === sourceGroupId);

    if (!this.isDataCenterSourceGroup(sourceGroup)) {
      return;
    }

    const selectedDataCenter = this.groupDataCenterSelections[sourceGroupId] || '';

    this.bundleGroups
      .filter((group) => this.isDataCenterDependentGroup(group))
      .forEach((group) => {
        group.items.forEach((item) => {
          if (!this.selectedItems[group.id]?.[item.id]) {
            return;
          }

          if (!this.itemMatchesDataCenter(item, selectedDataCenter)) {
            delete this.selectedItems[group.id][item.id];
            item.isSelected = false;
            item.isDisabled = true;
            item.quantity = item.defaultQuantity || 1;
            item.contractPeriod = null;
            item.dataCenter = null;
            return;
          }

          this.selectedItems[group.id][item.id].dataCenter =
            this.resolveSelectedDataCenter(this.selectedItems[group.id][item.id]);
        });
      });

    this.bundleConfig = { ...this.bundleConfig };
  }

  handlePreviousPage() {
    this.currentPage = Math.max(1, this.currentPage - 1);
  }

  handleNextPage() {
    const totalPages = this.activeGroup?.totalPages || 1;
    this.currentPage = Math.min(totalPages, this.currentPage + 1);
  }

  handleDecreaseQuantity(event) {
    const { groupId, itemId } = event.currentTarget.dataset;
    this.updateItemQuantity(groupId, itemId, -1);
  }

  handleIncreaseQuantity(event) {
    const { groupId, itemId } = event.currentTarget.dataset;
    this.updateItemQuantity(groupId, itemId, 1);
  }

  handleQuantityChange(event) {
    const { groupId, itemId } = event.currentTarget.dataset;
    const group = this.bundleConfig?.groups?.find((entry) => entry.id === groupId);
    const item = group?.items?.find((entry) => entry.id === itemId);

    if (!item || item.isDisabled || event.target.value === '') {
      return;
    }

    const nextQuantity = this.normalizeQuantity(event.target.value);
    item.quantity = nextQuantity;

    if (this.selectedItems[groupId]?.[itemId]) {
      this.selectedItems[groupId][itemId].quantity = nextQuantity;
    }

    this.bundleConfig = { ...this.bundleConfig };
  }

  handleTermChange(event) {
    const { groupId, itemId } = event.currentTarget.dataset;
    const group = this.bundleConfig?.groups?.find((entry) => entry.id === groupId);
    const item = group?.items?.find((entry) => entry.id === itemId);

    if (!item || item.isDisabled) {
      return;
    }

    const nextContractPeriod = this.normalizeContractPeriod(event.target.value);
    item.contractPeriod = nextContractPeriod;

    if (this.selectedItems[groupId]?.[itemId]) {
      this.selectedItems[groupId][itemId].contractPeriod = nextContractPeriod;
    }

    this.bundleConfig = { ...this.bundleConfig };
  }

  updateItemQuantity(groupId, itemId, delta) {
    const group = this.bundleConfig?.groups?.find((entry) => entry.id === groupId);
    const item = group?.items?.find((entry) => entry.id === itemId);

    if (!item || item.isDisabled) {
      return;
    }

    const nextQuantity = Math.max(1, this.normalizeQuantity(item.quantity) + delta);
    item.quantity = nextQuantity;

    if (this.selectedItems[groupId]?.[itemId]) {
      this.selectedItems[groupId][itemId].quantity = nextQuantity;
    }

    this.bundleConfig = { ...this.bundleConfig };
  }

  handleItemSelection(event) {
    const { groupId, itemId } = event.currentTarget.dataset;
    const isChecked = event.currentTarget.checked;

    if (!this.selectedItems[groupId]) {
      this.selectedItems[groupId] = {};
    }

    const group = this.bundleConfig.groups.find((g) => g.id === groupId);
    const item = group?.items.find((i) => i.id === itemId);

    if (!item) return;

    if (isChecked) {
      // Update selected items tracking
      this.selectedItems[groupId][itemId] = {
        selected: true,
        quantity: item.quantity || 1,
        groupId,
        bundleProductId: this.bundleProductIdInternal,
        productId: item.childProductId,
        productName: item.childProductName,
        allowedDataCenterOptions: item.allowedDataCenterOptions || [],
        dataCenter: null,
        contractPeriod: this.normalizeContractPeriod(item.contractPeriod)
      };
      this.selectedItems[groupId][itemId].dataCenter =
        this.resolveSelectedDataCenter(this.selectedItems[groupId][itemId]);

      // Update item UI properties
      item.isSelected = true;
      item.isDisabled = false;
    } else {
      // Remove from selected
      delete this.selectedItems[groupId][itemId];

      // Update item UI properties
      item.isSelected = false;
      item.isDisabled = true;
      item.quantity = item.defaultQuantity || 1;
      item.contractPeriod = null;
      item.dataCenter = null;
    }

    this.bundleConfig = { ...this.bundleConfig };
  }

  handleAddToCart() {
    if (!this.recordId) {
      this.dispatchEvent(
        new ShowToastEvent({
          title: 'Error',
          message: 'Quote record was not found.',
          variant: 'error'
        })
      );
      return;
    }

    const items = this.selectedBundleItems;

    if (!items.length) {
      this.dispatchEvent(
        new ShowToastEvent({
          title: 'Error',
          message: 'Select at least one bundle item to save.',
          variant: 'error'
        })
      );
      return;
    }

    if (this.hasMissingRequiredGroups) {
      this.showMissingRequiredGroupsError();
      return;
    }

    if (this.hasInvalidSelectedTerms) {
      this.dispatchEvent(
        new ShowToastEvent({
          title: 'Error',
          message: 'Enter a term in months for each selected bundle product before saving.',
          variant: 'error'
        })
      );
      return;
    }

    if (this.hasMissingDataCenterSelections) {
      this.showMissingDataCenterError();
      return;
    }

    this.isSaving = true;

    createQuoteLineItems({
      quoteId: this.recordId,
      items
    })
      .then(() => {
        this.dispatchEvent(
          new ShowToastEvent({
            title: 'Success',
            message: `${items.length} bundle item${items.length === 1 ? '' : 's'} added to the quote`,
            variant: 'success'
          })
        );

        this.dispatchEvent(
          new CustomEvent('bundlesaved', {
            detail: {
              bundleProductId: this.bundleProductIdInternal,
              bundleProductName: this.bundleProductName,
              savedCount: items.length
            },
            bubbles: true,
            composed: true
          })
        );
      })
      .catch((error) => {
        this.dispatchEvent(
          new ShowToastEvent({
            title: 'Error',
            message: error.body?.message || error.message || 'Failed to save bundle items.',
            variant: 'error'
          })
        );
      })
      .finally(() => {
        this.isSaving = false;
      });
  }

  handleClose() {
    this.dispatchEvent(
      new CustomEvent('closeconfiguration', {
        bubbles: true,
        composed: true
      })
    );
  }

  isItemSelected(groupId, itemId) {
    return this.selectedItems[groupId]?.[itemId]?.selected || false;
  }

  getItemSelected(groupId, itemId) {
    return this.selectedItems[groupId]?.[itemId]?.selected ? true : false;
  }

  notItemSelected(groupId, itemId) {
    return !this.isItemSelected(groupId, itemId);
  }

  getItemQuantity(groupId, itemId) {
    return this.selectedItems[groupId]?.[itemId]?.quantity || 1;
  }

  get selectedBundleItems() {
    return this.selectedBundleEntries.map((selectedItem) => ({
      bundleProductId: selectedItem.bundleProductId,
      productId: selectedItem.productId,
      quantity: selectedItem.quantity,
      contractPeriod: selectedItem.contractPeriod,
      dataCenter: this.resolveSelectedDataCenter(selectedItem)
    }));
  }

  get addButtonDisabled() {
    return (
      this.isSaving ||
      !this.selectedBundleItems.length ||
      this.hasInvalidSelectedTerms ||
      this.hasMissingDataCenterSelections
    );
  }

  get addButtonLabel() {
    if (!this.isSaving && this.selectedBundleItems.length && this.hasMissingRequiredGroups) {
      return 'Select Required Groups';
    }

    if (!this.isSaving && this.selectedBundleItems.length && this.hasInvalidSelectedTerms) {
      return 'Enter Term to Save';
    }

    if (!this.isSaving && this.selectedBundleItems.length && this.hasMissingDataCenterSelections) {
      return 'Select Data Center';
    }

    return this.isSaving ? 'Saving...' : 'Save Bundle to Quote';
  }

  handleReviewSelection() {
    if (!this.selectedBundleItems.length) {
      this.dispatchEvent(
        new ShowToastEvent({
          title: 'Error',
          message: 'Select at least one bundle item before review.',
          variant: 'error'
        })
      );
      return;
    }

    if (this.hasMissingRequiredGroups) {
      this.showMissingRequiredGroupsError();
      return;
    }

    if (this.hasInvalidSelectedTerms) {
      this.dispatchEvent(
        new ShowToastEvent({
          title: 'Error',
          message: 'Enter a term in months for each selected bundle product before review.',
          variant: 'error'
        })
      );
      return;
    }

    if (this.hasMissingDataCenterSelections) {
      this.showMissingDataCenterError();
      return;
    }

    this.currentStep = 'review';
  }

  showMissingRequiredGroupsError() {
    this.dispatchEvent(
      new ShowToastEvent({
        title: 'Required selection missing',
        message: `Select at least one product from: ${this.missingRequiredGroupNames}.`,
        variant: 'error'
      })
    );
  }

  showMissingDataCenterError() {
    this.dispatchEvent(
      new ShowToastEvent({
        title: 'Data center required',
        message: 'Select a data center for the product group before saving.',
        variant: 'error'
      })
    );
  }

  handleBackToSelection() {
    this.currentStep = 'select';
  }

  handleToggleReviewGroup(event) {
    const groupId = event.currentTarget.dataset.groupId;
    this.collapsedReviewGroups = {
      ...this.collapsedReviewGroups,
      [groupId]: !this.collapsedReviewGroups[groupId]
    };
  }

  handleRemoveReviewItem(event) {
    const { groupId, itemId } = event.currentTarget.dataset;
    const group = this.bundleConfig?.groups?.find((entry) => entry.id === groupId);
    const item = group?.items?.find((entry) => entry.id === itemId);

    if (!item) {
      return;
    }

    if (this.selectedItems[groupId]?.[itemId]) {
      delete this.selectedItems[groupId][itemId];
    }

    item.isSelected = false;
    item.isDisabled = true;
    item.quantity = item.defaultQuantity || 1;
    item.contractPeriod = null;
    item.dataCenter = null;

    this.bundleConfig = { ...this.bundleConfig };

    if (!this.selectedBundleItems.length) {
      this.currentStep = 'select';
    }
  }

  get showPagination() {
    return (this.activeGroup?.totalPages || 1) > 1;
  }

  get pageSummary() {
    if (!this.activeGroup?.totalItems) {
      return '0 items';
    }

    return `${this.activeGroup.rangeStart}-${this.activeGroup.rangeEnd} of ${this.activeGroup.totalItems}`;
  }

  get previousDisabled() {
    return (this.activeGroup?.currentPage || 1) <= 1;
  }

  get nextDisabled() {
    return (this.activeGroup?.currentPage || 1) >= (this.activeGroup?.totalPages || 1);
  }

  clearGroupSearchDebounce() {
    if (this.groupSearchDebounceTimeout) {
      clearTimeout(this.groupSearchDebounceTimeout);
      this.groupSearchDebounceTimeout = null;
    }
  }
}