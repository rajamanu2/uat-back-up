import { LightningElement, api, track, wire } from 'lwc';
import getProducts from '@salesforce/apex/BrowseCatalogController.getProducts';
import createQuoteLineItems from '@salesforce/apex/BundleProductController.createQuoteLineItems';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { publish, MessageContext } from 'lightning/messageService';
import QUOTE_LINE_ITEMS_UPDATED from '@salesforce/messageChannel/Quote_Line_Items_Updated__c';

const PAGE_SIZE = 5;

export default class BrowseCatalog extends LightningElement {
  @api recordId;

  @track products = [];
  @track isLoading = true;
  @track isSaving = false;
  @track errorMessage = '';
  @track searchTerm = '';
  @track currentPage = 1;

  @wire(MessageContext)
  messageContext;

  connectedCallback() {
    this.loadProducts();
  }

  get filteredProducts() {
    const searchKey = this.searchTerm.trim().toLowerCase();
    const matchingProducts = this.products.filter((product) => {
      if (!searchKey) {
        return true;
      }

      return (
        product.name.toLowerCase().includes(searchKey) ||
        product.typeLabel.toLowerCase().includes(searchKey)
      );
    });

    const bundleProducts = matchingProducts
      .filter((product) => product.isBundle)
      .sort((first, second) => first.name.localeCompare(second.name));

    const standaloneProducts = matchingProducts
      .filter((product) => product.isStandalone)
      .sort((first, second) => first.name.localeCompare(second.name));

    return [...bundleProducts, ...standaloneProducts];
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

  loadProducts() {
    this.isLoading = true;
    this.errorMessage = '';

    getProducts()
      .then((result) => {
        this.products = result.map((product) => this.normalizeProduct(product));
        this.currentPage = 1;
        this.isLoading = false;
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
    const quantity = this.normalizeQuantity(overrides.quantity ?? product.quantity ?? 1);
    const isSelected = isStandalone && Boolean(overrides.isSelected ?? product.isSelected);

    return {
      ...product,
      ...overrides,
      productType,
      isBundle,
      isStandalone,
      isSelected,
      typeLabel: isBundle ? 'Bundle Product' : 'Standalone Product',
      helperText: isBundle ? 'Click anywhere on this row to configure groups.' : '',
      quantity,
      unitLabel: unit,
      showSelection: isStandalone,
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

  normalizeQuantity(value) {
    const quantity = parseInt(value, 10);
    return Number.isNaN(quantity) || quantity < 1 ? 1 : quantity;
  }

  updateProduct(productId, updates) {
    this.products = this.products.map((product) =>
      product.id === productId
        ? this.normalizeProduct(product, { ...product, ...updates })
        : product
    );
    this.notifySelectionChange();
  }

  notifySelectionChange() {
    this.dispatchEvent(
      new CustomEvent('selectionchange', {
        detail: {
          selectedCount: this.selectedStandaloneCount,
          isSaving: this.isSaving,
        },
      })
    );
  }

  handleSearchChange(event) {
    this.searchTerm = event.target.value || '';
    this.currentPage = 1;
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

  handleSelectionChange(event) {
    const productId = event.currentTarget.dataset.productId;
    const product = this.products.find((entry) => entry.id === productId);

    if (!product || !product.isStandalone) {
      return;
    }

    this.updateProduct(productId, { isSelected: event.currentTarget.checked });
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

    const items = this.selectedStandaloneProducts.map((product) => ({
      productId: product.id,
      quantity: product.quantity,
    }));

    if (!items.length) {
      this.dispatchEvent(
        new ShowToastEvent({
          title: 'Error',
          message: 'Select at least one standalone product to save.',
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
                quantity: 1,
              })
            : product
        );

        publish(this.messageContext, QUOTE_LINE_ITEMS_UPDATED, {
          quoteId: this.recordId,
        });

        this.dispatchEvent(
          new ShowToastEvent({
            title: 'Success',
            message: `${savedCount} product${savedCount === 1 ? '' : 's'} added to the quote`,
            variant: 'success',
          })
        );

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