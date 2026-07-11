trigger QuoteLineItemApprovalLock on QuoteLineItem (before insert, before update, before delete) {
    QuoteLineItemApprovalLockGuard.preventChanges(
        Trigger.isDelete ? null : Trigger.new,
        Trigger.isInsert ? null : Trigger.old
    );
}