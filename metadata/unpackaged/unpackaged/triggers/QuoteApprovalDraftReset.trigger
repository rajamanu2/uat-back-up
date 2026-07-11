trigger QuoteApprovalDraftReset on Quote (before update) {
    QuoteApprovalDraftResetHandler.preventPendingApprovalEdits(Trigger.new, Trigger.oldMap);
    QuoteApprovalDraftResetHandler.populateApprovalSummaryOnInReview(Trigger.new, Trigger.oldMap);
    QuoteApprovalDraftResetHandler.clearApprovalSummaryOnDraft(Trigger.new, Trigger.oldMap);
}