import { LightningElement, api, wire } from 'lwc';
import { refreshApex } from '@salesforce/apex';
import getDataCentreSummary from '@salesforce/apex/OpportunityDataCentreController.getDataCentreSummary';

export default class OpportunityDataCentreSummary extends LightningElement {
  @api recordId;
  wiredSummary;

  @wire(getDataCentreSummary, { opportunityId: '$recordId' })
  summaryWire(result) {
    this.wiredSummary = result;
  }

  get summary() {
    return this.wiredSummary?.data;
  }

  get rows() {
    return this.summary?.rows || [];
  }

  get hasRows() {
    return this.rows.length > 0;
  }

  get isLoading() {
    return !this.wiredSummary?.data && !this.wiredSummary?.error;
  }

  get errorMessage() {
    return this.wiredSummary?.error?.body?.message || this.wiredSummary?.error?.message;
  }

  get emptyMessage() {
    return this.summary?.message || 'No data centre selections found.';
  }

  handleRefresh() {
    refreshApex(this.wiredSummary);
  }
}