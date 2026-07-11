import { LightningElement, api, wire } from 'lwc';
import { CurrentPageReference } from 'lightning/navigation';
import getApprovalHistory from '@salesforce/apex/QuoteApprovalHistoryController.getApprovalHistory';
import reviewApprovalWorkItem from '@salesforce/apex/QuoteApprovalHistoryController.reviewApprovalWorkItem';
import { refreshApex } from '@salesforce/apex';
import { getRecord, notifyRecordUpdateAvailable } from 'lightning/uiRecordApi';
import { RefreshEvent } from 'lightning/refresh';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import userId from '@salesforce/user/Id';

const APPROVAL_WORK_ITEM_PREFIX = '9jR';
const QUOTE_PREFIX = '0Q0';
const QUOTE_FIELDS = ['Quote.Status', 'Quote.LastModifiedDate'];

const LIST_VIEWS = [
    { label: 'All Approval Submissions', value: 'all' },
    { label: 'My Approval Submissions', value: 'my' },
    { label: 'Pending Approval Submissions', value: 'pending' },
    { label: 'Recently Viewed (Pinned list)', value: 'recent' }
];

const ADDITIONAL_INFO_OPTIONS = [
    { label: 'Rejected - Technical issues', value: 'Rejected - Technical issues', decisions: ['Rejected'] },
    { label: 'Rejected - Cost/Financial Issues', value: 'Rejected - Cost/Financial Issues', decisions: ['Rejected'] },
    { label: 'Rejected - Service Reliability/Complexity', value: 'Rejected - Service Reliability/Complexity', decisions: ['Rejected'] },
    { label: 'Rejected - Unsupported Product', value: 'Rejected - Unsupported Product', decisions: ['Rejected'] },
    { label: 'Rejected - Insufficient Market Value', value: 'Rejected - Insufficient Market Value', decisions: ['Rejected'] },
    { label: 'Rejected - Legal terms not approved', value: 'Rejected - Legal terms not approved', decisions: ['Rejected'] },
    { label: 'Rejected - No Board approval', value: 'Rejected - No Board approval', decisions: ['Rejected'] },
    { label: 'Rejected - Credit Worthiness', value: 'Rejected - Credit Worthiness', decisions: ['Rejected'] },
    { label: 'Rejected - Inaccurate Account Details', value: 'Rejected - Inaccurate Account Details', decisions: ['Rejected'] },
    { label: 'Approved - Retention', value: 'Approved - Retention', decisions: ['Approved'] },
    { label: 'Approved - Future Opportunities', value: 'Approved - Future Opportunities', decisions: ['Approved'] },
    { label: 'Approved - Prime Prospect', value: 'Approved - Prime Prospect', decisions: ['Approved'] },
    { label: 'Approved - Customer Required', value: 'Approved - Customer Required', decisions: ['Approved'] },
    { label: 'Approved - Strategic Account/Vertical', value: 'Approved - Strategic Account/Vertical', decisions: ['Approved'] },
    { label: 'Approved - Competitive Match', value: 'Approved - Competitive Match', decisions: ['Approved'] },
    { label: 'Approved - Deal Desk Approved', value: 'Approved - Deal Desk Approved', decisions: ['Approved'] },
    { label: 'Approved - SA Reviewed', value: 'Approved - SA Reviewed', decisions: ['Approved'] },
    { label: 'Approved - SA Reviewed (non-STD)', value: 'Approved - SA Reviewed (non-STD)', decisions: ['Approved'] },
    { label: 'Approved - Legal terms approved', value: 'Approved - Legal terms approved', decisions: ['Approved'] },
    { label: 'Approved - Meets Finance Requirements', value: 'Approved - Meets Finance Requirements', decisions: ['Approved'] },
    { label: 'Approved', value: 'Approved', decisions: ['Approved'] }
];

const PENDING_NAV_ITEM_API_NAME = 'Approval_Work_Items';

export default class QuoteApprovalHistory extends LightningElement {
    _recordId;
    approvalContextId = null;

    allRows = [];
    rows = [];
    errorMessage;
    wiredApprovalHistoryResult;
    selectedListView = 'pending';
    isListViewMenuOpen = false;
    listSearchTerm = '';
    isReviewModalOpen = false;
    isReviewing = false;
    reviewWorkItemId;
    reviewDecision;
    reviewAdditionalInfo = [];
    reviewComments = '';
    quoteRefreshKey;
    isWorkItemCommentsExpanded = false;

    @wire(CurrentPageReference)
    setCurrentPageReference(pageReference) {
        const recordIdFromState = pageReference?.state?.c__recordId;
        if (recordIdFromState && !this.recordId) {
            this.recordId = recordIdFromState;
        }
        if (pageReference?.type === 'standard__navItemPage' && pageReference?.attributes?.apiName === PENDING_NAV_ITEM_API_NAME) {
            this.selectedListView = 'pending';
            if (this.allRows.length) {
                this.applyListViewFilter();
            }
        }
    }

    @api
    get recordId() {
        return this._recordId;
    }

    set recordId(value) {
        this._recordId = value;
        this.approvalContextId = value || null;
    }

    @wire(getApprovalHistory, { quoteId: '$approvalContextId' })
    wiredApprovalHistory(result) {
        this.wiredApprovalHistoryResult = result;
        const { data, error } = result;

        if (data) {
            this.allRows = data.map((row, index) => ({
                ...row,
                rowKey: `${row.approvalSubmissionId || 'submission'}-${row.approvalWorkItemId || index}`,
                relatedRecordUrl: row.relatedRecordId
                    ? `/lightning/r/Quote/${row.relatedRecordId}/view`
                    : null,
                submissionUrl: row.approvalSubmissionId
                    ? `/lightning/r/ApprovalSubmission/${row.approvalSubmissionId}/view`
                    : null,
                workItemUrl: row.approvalWorkItemId
                    ? `/lightning/r/ApprovalWorkItem/${row.approvalWorkItemId}/view`
                    : null,
                canReview: row.canReview,
                displayWorkItemStatus: this.getDisplayWorkItemStatus(row.workItemStatus),
                createdDateLabel: this.formatDate(row.submissionCreatedDate)
            }));
            this.applyListViewFilter();
            this.errorMessage = undefined;
        } else if (error) {
            this.allRows = [];
            this.rows = [];
            this.errorMessage = error.body?.message || 'Unable to load approval history.';
        }
    }

    @wire(getRecord, { recordId: '$quoteRecordIdForWire', fields: QUOTE_FIELDS })
    wiredQuoteRecord({ data }) {
        if (!data) {
            return;
        }

        const refreshKey = `${data.fields.Status?.value || ''}-${data.fields.LastModifiedDate?.value || ''}`;
        if (this.quoteRefreshKey && this.quoteRefreshKey !== refreshKey && this.wiredApprovalHistoryResult) {
            refreshApex(this.wiredApprovalHistoryResult);
        }
        this.quoteRefreshKey = refreshKey;
    }

    get isWorkItemContext() {
        return this.recordId?.startsWith(APPROVAL_WORK_ITEM_PREFIX);
    }

    get quoteRecordIdForWire() {
        return this.recordId?.startsWith(QUOTE_PREFIX) ? this.recordId : undefined;
    }

    get hasRows() {
        return this.rows.length > 0;
    }

    get hasError() {
        return Boolean(this.errorMessage);
    }

    get rowCount() {
        return this.rows.length;
    }

    get rowCountLabel() {
        return `${this.rowCount} ${this.rowCount === 1 ? 'item' : 'items'}`;
    }

    get selectedListViewLabel() {
        return LIST_VIEWS.find((view) => view.value === this.selectedListView)?.label || LIST_VIEWS[0].label;
    }

    get visibleListViews() {
        const searchTerm = this.listSearchTerm.trim().toLowerCase();
        return LIST_VIEWS
            .filter((view) => !searchTerm || view.label.toLowerCase().includes(searchTerm))
            .map((view) => ({
                ...view,
                selected: view.value === this.selectedListView,
                className: view.value === this.selectedListView ? 'menu-option selected' : 'menu-option'
            }));
    }

    get showEmptyState() {
        return !this.hasRows && !this.hasError;
    }

    get hasCommentRows() {
        return this.commentRows.length > 0;
    }

    get workItemToggleIcon() {
        return this.isWorkItemCommentsExpanded ? 'utility:chevrondown' : 'utility:chevronright';
    }

    get workItemToggleLabel() {
        return this.isWorkItemCommentsExpanded ? 'Hide approval comments' : 'Show approval comments';
    }

    get workItemQuoteTitle() {
        return this.commentRows[0]?.relatedRecordName || 'Quote Approval History';
    }

    get workItemQuoteMeta() {
        const count = this.commentRows.length;
        return `${count} ${count === 1 ? 'approval entry' : 'approval entries'}`;
    }

    get commentRows() {
        return this.allRows
            .filter((row) => row.displayComments || row.workItemStatus)
            .map((row) => ({
                ...row,
                reviewerLabel: row.reviewedByName || row.assignedToName || '',
                reviewedDateLabel: this.formatDate(row.reviewedDate || row.workItemCreatedDate || row.submissionCreatedDate),
                displayWorkItemStatus: this.getDisplayWorkItemStatus(row.workItemStatus || row.submissionStatus),
                statusClass: `status-pill ${this.getStatusClass(row.workItemStatus || row.submissionStatus)}`
            }));
    }

    get reviewDecisionLabel() {
        return this.reviewDecision === 'Rejected' ? 'Reject' : 'Approve';
    }

    get reviewModalTitle() {
        return `${this.reviewDecisionLabel} Approval`;
    }

    get reviewAdditionalInfoOptions() {
        return ADDITIONAL_INFO_OPTIONS
            .filter((option) => option.decisions.includes(this.reviewDecision))
            .map(({ label, value }) => ({ label, value }));
    }

    get reviewConfirmButtonClass() {
        return this.reviewDecision === 'Rejected'
            ? 'slds-button slds-button_destructive'
            : 'slds-button slds-button_brand';
    }

    toggleListViewMenu() {
        this.isListViewMenuOpen = !this.isListViewMenuOpen;
    }

    closeListViewMenu() {
        this.isListViewMenuOpen = false;
    }

    handleListSearch(event) {
        this.listSearchTerm = event.target.value;
    }

    handleListViewSelect(event) {
        this.selectedListView = event.currentTarget.dataset.value;
        this.isListViewMenuOpen = false;
        this.listSearchTerm = '';
        this.applyListViewFilter();
    }

    toggleWorkItemComments() {
        this.isWorkItemCommentsExpanded = !this.isWorkItemCommentsExpanded;
    }

    applyListViewFilter() {
        let filteredRows = [...this.allRows];

        if (this.selectedListView === 'my') {
            filteredRows = filteredRows.filter((row) => row.assignedToId === userId);
        } else if (this.selectedListView === 'pending') {
            filteredRows = filteredRows.filter(
                (row) => row.workItemStatus === 'Assigned' || (!row.workItemStatus && row.submissionStatus === 'InProgress')
            );
        }

        this.rows = filteredRows.map((row, index) => ({
            ...row,
            rowClass: index % 2 === 0 ? 'row-tint' : ''
        }));
    }

    openReviewModal(event) {
        this.reviewWorkItemId = event.currentTarget.dataset.id;
        this.reviewDecision = event.currentTarget.dataset.decision;
        this.reviewAdditionalInfo = [];
        this.reviewComments = '';
        this.isReviewModalOpen = true;
    }

    closeReviewModal() {
        if (this.isReviewing) {
            return;
        }

        this.isReviewModalOpen = false;
        this.reviewWorkItemId = null;
        this.reviewDecision = null;
        this.reviewAdditionalInfo = [];
        this.reviewComments = '';
    }

    handleReviewAdditionalInfoChange(event) {
        this.reviewAdditionalInfo = event.detail.value;
    }

    handleReviewCommentsChange(event) {
        this.reviewComments = event.target.value;
    }

    async submitReview() {
        if (this.isReviewing) {
            return;
        }
        if (!this.reviewWorkItemId || !this.reviewDecision) {
            return;
        }
        const additionalInfoInput = this.template.querySelector('lightning-dual-listbox');
        if (additionalInfoInput && !additionalInfoInput.checkValidity()) {
            additionalInfoInput.reportValidity();
            return;
        }

        this.isReviewing = true;
        try {
            await reviewApprovalWorkItem({
                approvalWorkItemId: this.reviewWorkItemId,
                decision: this.reviewDecision,
                additionalInfo: this.reviewAdditionalInfo,
                comments: this.reviewComments
            });
            this.showToast('Approval Updated', `Approval ${this.reviewDecision.toLowerCase()}.`, 'success');
            this.isReviewModalOpen = false;
            await notifyRecordUpdateAvailable([{ recordId: this.recordId }]);
            await refreshApex(this.wiredApprovalHistoryResult);
            this.dispatchEvent(new RefreshEvent());
        } catch (error) {
            const message = this.reduceError(error);
            if (this.isNoLongerPendingError(message)) {
                this.showToast('Approval Already Updated', 'Refreshing the latest approval status.', 'info');
                this.isReviewModalOpen = false;
                await refreshApex(this.wiredApprovalHistoryResult);
                this.dispatchEvent(new RefreshEvent());
            } else {
                this.showToast('Action Failed', message, 'error');
            }
        } finally {
            this.isReviewing = false;
        }
    }

    showToast(title, message, variant) {
        this.dispatchEvent(
            new ShowToastEvent({
                title,
                message,
                variant
            })
        );
    }

    reduceError(error) {
        if (Array.isArray(error?.body)) {
            return error.body.map((item) => item.message).join(', ');
        }
        if (error?.body?.message) {
            return error.body.message;
        }
        if (error?.body?.output?.errors?.length) {
            return error.body.output.errors.map((item) => item.message).join(', ');
        }
        if (error?.message) {
            return error.message;
        }
        return 'Unable to update approval.';
    }

    isNoLongerPendingError(message) {
        return (message || '').toLowerCase().includes('no longer pending');
    }

    formatDate(value) {
        if (!value) {
            return '';
        }

        return new Intl.DateTimeFormat('en-US', {
            year: 'numeric',
            month: 'short',
            day: 'numeric',
            hour: 'numeric',
            minute: '2-digit'
        }).format(new Date(value));
    }

    getStatusClass(status) {
        const normalizedStatus = (status || '').toLowerCase();

        if (normalizedStatus === 'approved') {
            return 'status-approved';
        }
        if (normalizedStatus === 'rejected') {
            return 'status-rejected';
        }
        if (normalizedStatus === 'assigned' || normalizedStatus === 'inprogress' || normalizedStatus === 'in progress') {
            return 'status-pending';
        }
        if (normalizedStatus === 'canceled' || normalizedStatus === 'cancelled') {
            return 'status-canceled';
        }

        return 'status-neutral';
    }

    getDisplayWorkItemStatus(status) {
        const normalizedStatus = (status || '').toLowerCase();
        return normalizedStatus === 'assigned' ? 'Pending' : status;
    }
}