trigger OpportunitySyncMetricStamp on Opportunity (after insert, after update) {
    QuoteSyncMetricStampService.stampForSyncedQuoteChanges(Trigger.new, Trigger.oldMap);
}