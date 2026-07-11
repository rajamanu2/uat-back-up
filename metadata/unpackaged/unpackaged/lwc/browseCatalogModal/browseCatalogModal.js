import { LightningElement, api } from 'lwc';
import { RefreshEvent } from 'lightning/refresh';
import { CloseActionScreenEvent } from 'lightning/actions';
import { notifyRecordUpdateAvailable } from 'lightning/uiRecordApi';

const BROWSE_CATALOG_REFRESH_EVENT = 'browsecatalogrefresh';

export default class BrowseCatalogModal extends LightningElement {
  @api recordId;
  @api objectApiName;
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

  @api invoke() {
    this.isOpen = true;
    this.resetState();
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

  get saveButtonLabel() {
    if (this.isSaving) {
      return 'Saving...';
    }

    return this.selectedCount > 0
      ? this.shouldReviewStandaloneBeforeSave
        ? 'Review Selection'
        : `Save ${this.selectedCount} Item${this.selectedCount === 1 ? '' : 's'}`
      : 'Save to Quote';
  }

  get footerStatus() {
    if (this.isBundleConfigurationOpen) {
      return 'Configure the bundle and save its child products to the quote.';
    }

    if (this.selectedCount > 0) {
      if (this.hasInvalidSelection) {
        return 'Complete the required fields for each selected product or custom line item.';
      }

      if (this.shouldReviewStandaloneBeforeSave) {
        return `${this.selectedCount} standalone product${this.selectedCount === 1 ? '' : 's'} ready to review`;
      }

      return `${this.selectedCount} item${this.selectedCount === 1 ? '' : 's'} ready to save`;
    }

    return 'Select standalone products or add a custom line item, then save them to the quote.';
  }

  handleShowConfiguration(event) {
    this.activeBundleProductId = event.detail?.productId;
    this.activeBundleProductName = event.detail?.productName;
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

  handleQuoteSaved() {
    this.dispatchBrowseCatalogRefresh();
    this.handleClose();
    this.refreshQuoteView();
  }

  handleBundleClose() {
    this.activeBundleProductId = null;
    this.activeBundleProductName = null;
  }

  handleBundleSaved() {
    this.dispatchBrowseCatalogRefresh();
    this.handleClose();
    this.refreshQuoteView();
  }

  handleClose() {
    this.isOpen = false;
    this.resetState();
    this.dispatchEvent(new CloseActionScreenEvent());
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

  async refreshQuoteView() {
    if (this.recordId) {
      try {
        await notifyRecordUpdateAvailable([{ recordId: this.recordId }]);
      } catch (error) {
        // eslint-disable-next-line no-console
        console.warn('Unable to notify record update availability', error);
      }
    }

    this.dispatchEvent(new RefreshEvent());

  }

  dispatchBrowseCatalogRefresh() {
    if (!this.recordId) {
      return;
    }

    window.dispatchEvent(
      new CustomEvent(BROWSE_CATALOG_REFRESH_EVENT, {
        detail: { recordId: this.recordId }
      })
    );
  }
}