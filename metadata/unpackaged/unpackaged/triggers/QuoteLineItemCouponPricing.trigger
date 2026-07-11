trigger QuoteLineItemCouponPricing on QuoteLineItem (before insert, before update) {
    Set<Id> pricebookEntryIds = new Set<Id>();
    for (QuoteLineItem line : Trigger.new) {
        if (line.PricebookEntryId != null) {
            pricebookEntryIds.add(line.PricebookEntryId);
        }
    }

    if (pricebookEntryIds.isEmpty()) {
        return;
    }

    Map<Id, PricebookEntry> entriesById = new Map<Id, PricebookEntry>([
        SELECT Id, UnitPrice, Product2.Is_Coupon_Product__c
        FROM PricebookEntry
        WHERE Id IN :pricebookEntryIds
    ]);

    for (QuoteLineItem line : Trigger.new) {
        PricebookEntry entry = entriesById.get(line.PricebookEntryId);
        if (entry == null || entry.Product2 == null || entry.Product2.Is_Coupon_Product__c != true) {
            continue;
        }

        Decimal sourcePrice = line.UnitPrice != null ? line.UnitPrice : entry.UnitPrice;
        if (sourcePrice == null) {
            continue;
        }

        line.UnitPrice = -Math.abs(sourcePrice);
    }
}