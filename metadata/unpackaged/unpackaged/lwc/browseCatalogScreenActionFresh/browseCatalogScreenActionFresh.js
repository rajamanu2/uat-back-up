import { LightningElement, api } from 'lwc';
import { RefreshEvent } from 'lightning/refresh';
import { CloseActionScreenEvent } from 'lightning/actions';
import { notifyRecordUpdateAvailable } from 'lightning/uiRecordApi';

const BROWSE_CATALOG_REFRESH_EVENT = 'browsecatalogrefresh';

export default class BrowseCatalogScreenActionFresh extends LightningElement {
  @api recordId;
  @api objectApiName;
  @api initialBundleProductId;
  @api initialBundleProductName;
  isOpen = true;
  selectedCount = 0;
  isSaving = false;
  hasInvalidSelection = false;
  hasStandaloneSelection = false;
  hasCustomItemDraft = false;
  activeCatalogTab = 'catalog';
  isStandaloneReviewVisible = false;
  activeBundleProductId;
  activeBundleProductName;
  backdropStyleApplied = false;
  hostChromeStyleApplied = false;

  renderedCallback() {
    this.applyHostBackdropOverride();
    this.applyHostChromeOverride();
  }

  disconnectedCallback() {
    this.restoreHostBackdrop();
    this.restoreHostChrome();
  }

  get saveDisabled() {
    return this.isSaving || this.selectedCount === 0 || this.hasInvalidSelection;
  }

  get shouldReviewStandaloneBeforeSave() {
    return (
      this.showCatalogView &&
      this.activeCatalogTab === 'catalog' &&
      this.hasStandaloneSelection &&
      !this.hasCustomItemDraft &&
      !this.isStandaloneReviewVisible
    );
  }

  get isBundleConfigurationOpen() {
    return Boolean(this.activeBundleProductId);
  }

  get modalTitle() {
    if (this.isBundleConfigurationOpen) {
      return `Configure ${this.activeBundleProductName}`;
    }

    return 'Browse Catalogs';
  }

  get showCatalogView() {
    return !this.isBundleConfigurationOpen;
  }

  get showFooter() {
    return !this.isBundleConfigurationOpen;
  }

  get modalContainerClass() {
    return this.isBundleConfigurationOpen
      ? 'modal-container modal-container--bundle'
      : 'modal-container modal-container--catalog';
  }

  get modalBodyClass() {
    return this.isBundleConfigurationOpen
      ? 'modal-body-content modal-body-content--bundle'
      : 'modal-body-content modal-body-content--catalog';
  }

  get saveButtonLabel() {
    if (this.isSaving) {
      return 'Saving...';
    }

    return this.selectedCount > 0
      ? this.shouldReviewStandaloneBeforeSave
        ? 'Review Selection'
        : `Save ${this.selectedCount} Product${this.selectedCount === 1 ? '' : 's'}`
      : 'Save to Quote';
  }

  get footerStatus() {
    if (this.isBundleConfigurationOpen) {
      return 'Configure the bundle and save its child products to the quote.';
    }

    if (this.selectedCount > 0) {
      if (this.hasInvalidSelection) {
        return 'Enter a term in months for each selected standalone product.';
      }

      if (this.shouldReviewStandaloneBeforeSave) {
        return `${this.selectedCount} standalone product${
          this.selectedCount === 1 ? '' : 's'
        } ready to review`;
      }

      return `${this.selectedCount} standalone product${
        this.selectedCount === 1 ? '' : 's'
      } selected`;
    }

    return 'Select standalone products, enter term and quantity, and save them to the quote.';
  }

  handleShowConfiguration(event) {
    this.activeBundleProductId = event.detail?.productId;
    this.activeBundleProductName = this.cleanBundleName(event.detail?.productName);
  }

  handleSelectionChange(event) {
    this.selectedCount = event.detail?.selectedCount || 0;
    this.isSaving = Boolean(event.detail?.isSaving);
    this.hasInvalidSelection = Boolean(event.detail?.hasInvalidSelection);
    this.hasStandaloneSelection = Boolean(event.detail?.hasStandaloneSelection);
    this.hasCustomItemDraft = Boolean(event.detail?.hasCustomItemDraft);
    this.activeCatalogTab = event.detail?.activeCatalogTab || 'catalog';
    this.isStandaloneReviewVisible = Boolean(event.detail?.isStandaloneReviewVisible);
  }

  handleSave() {
    const catalog = this.template.querySelector('c-browse-catalog-fresh');
    if (!catalog || this.saveDisabled) {
      return;
    }

    if (this.shouldReviewStandaloneBeforeSave) {
      const movedToReview = catalog.reviewSelection();
      this.isStandaloneReviewVisible = Boolean(movedToReview);
      return;
    }

    catalog.saveSelection();
  }

  async handleQuoteSaved() {
    await this.refreshQuoteView();
    this.handleClose();
  }

  handleBundleClose() {
    this.activeBundleProductId = null;
    this.activeBundleProductName = null;
  }

  async handleBundleSaved() {
    await this.refreshQuoteView();
    this.handleClose();
  }

  handleClose() {
    this.isOpen = false;
    this.restoreHostBackdrop();
    this.restoreHostChrome();
    this.resetState();
    this.dispatchEvent(new CustomEvent('browsecatalogmodalclose'));
    this.dispatchEvent(new CloseActionScreenEvent());
  }

  async refreshQuoteView() {
    if (this.recordId) {
      try {
        await notifyRecordUpdateAvailable([{ recordId: this.recordId }]);
      } catch (error) {
        // eslint-disable-next-line no-console
        console.warn('Unable to notify record update availability', error);
      }

      window.dispatchEvent(
        new CustomEvent(BROWSE_CATALOG_REFRESH_EVENT, {
          detail: { recordId: this.recordId }
        })
      );
    }

    this.dispatchEvent(new RefreshEvent());

    await new Promise((resolve) => {
      window.setTimeout(resolve, 250);
    });
  }

  resetState() {
    this.selectedCount = 0;
    this.isSaving = false;
    this.hasInvalidSelection = false;
    this.hasStandaloneSelection = false;
    this.hasCustomItemDraft = false;
    this.activeCatalogTab = 'catalog';
    this.isStandaloneReviewVisible = false;
    this.activeBundleProductId = null;
    this.activeBundleProductName = null;
  }

  cleanBundleName(name) {
    return String(name || '').replace(/^#\s*/, '');
  }

  applyHostBackdropOverride() {
    if (this.backdropStyleApplied) {
      return;
    }

    const backdrops = window.document.querySelectorAll('.slds-backdrop');
    backdrops.forEach((backdrop) => {
      backdrop.dataset.browseCatalogOriginalBackground = backdrop.style.background || '';
      backdrop.dataset.browseCatalogOriginalOpacity = backdrop.style.opacity || '';
      backdrop.dataset.browseCatalogOriginalBackdropFilter = backdrop.style.backdropFilter || '';
      backdrop.style.background = 'transparent';
      backdrop.style.opacity = '0';
      backdrop.style.backdropFilter = 'none';
    });

    this.backdropStyleApplied = backdrops.length > 0;
  }

  restoreHostBackdrop() {
    if (!this.backdropStyleApplied) {
      return;
    }

    const backdrops = window.document.querySelectorAll('.slds-backdrop');
    backdrops.forEach((backdrop) => {
      backdrop.style.background = backdrop.dataset.browseCatalogOriginalBackground || '';
      backdrop.style.opacity = backdrop.dataset.browseCatalogOriginalOpacity || '';
      backdrop.style.backdropFilter = backdrop.dataset.browseCatalogOriginalBackdropFilter || '';
      delete backdrop.dataset.browseCatalogOriginalBackground;
      delete backdrop.dataset.browseCatalogOriginalOpacity;
      delete backdrop.dataset.browseCatalogOriginalBackdropFilter;
    });

    this.backdropStyleApplied = false;
  }

  applyHostChromeOverride() {
    if (this.hostChromeStyleApplied) {
      return;
    }

    this.applyStyleOverride('.slds-modal__container', {
      background: 'transparent',
      boxShadow: 'none',
      padding: '0',
      maxWidth: '100vw',
      width: '100vw'
    });

    this.applyStyleOverride('.slds-modal__content', {
      background: 'transparent',
      boxShadow: 'none',
      border: 'none',
      padding: '0',
      overflow: 'visible'
    });

    this.applyStyleOverride('.slds-modal__header', {
      display: 'none',
      padding: '0',
      border: 'none',
      background: 'transparent',
      boxShadow: 'none'
    });

    this.applyStyleOverride('.slds-modal__footer', {
      display: 'none',
      padding: '0',
      border: 'none',
      background: 'transparent',
      boxShadow: 'none'
    });

    this.applyStyleOverride('.slds-modal__close', {
      display: 'none'
    });

    this.hostChromeStyleApplied = true;
  }

  restoreHostChrome() {
    if (!this.hostChromeStyleApplied) {
      return;
    }

    this.restoreStyleOverride('.slds-modal__container');
    this.restoreStyleOverride('.slds-modal__content');
    this.restoreStyleOverride('.slds-modal__header');
    this.restoreStyleOverride('.slds-modal__footer');
    this.restoreStyleOverride('.slds-modal__close');

    this.hostChromeStyleApplied = false;
  }

  applyStyleOverride(selector, styles) {
    const elements = window.document.querySelectorAll(selector);
    elements.forEach((element) => {
      Object.entries(styles).forEach(([property, value]) => {
        const dataKey = `browseCatalogOriginal${property.charAt(0).toUpperCase()}${property.slice(1)}`;
        if (!(dataKey in element.dataset)) {
          element.dataset[dataKey] = element.style[property] || '';
        }

        element.style[property] = value;
      });
    });
  }

  restoreStyleOverride(selector) {
    const elements = window.document.querySelectorAll(selector);
    elements.forEach((element) => {
      Object.keys(element.dataset)
        .filter((key) => key.startsWith('browseCatalogOriginal'))
        .forEach((key) => {
          const property = key
            .replace('browseCatalogOriginal', '')
            .replace(/^[A-Z]/, (match) => match.toLowerCase());

          element.style[property] = element.dataset[key] || '';
          delete element.dataset[key];
        });
    });
  }
}