trigger QuoteLineItemNetPriceValidation on QuoteLineItem (before insert, before update) {
    Set<Id> pricebookEntryIds = new Set<Id>();
    Set<Id> lineItemIds = new Set<Id>();
    for (QuoteLineItem line : Trigger.new) {
        if (line.PricebookEntryId != null) {
            pricebookEntryIds.add(line.PricebookEntryId);
        }
        if (line.Id != null) {
            lineItemIds.add(line.Id);
        }
    }

    Map<Id, PricebookEntry> pricebookEntriesById = pricebookEntryIds.isEmpty()
        ? new Map<Id, PricebookEntry>()
        : new Map<Id, PricebookEntry>([
            SELECT Id, UnitPrice, Product2.Is_Coupon_Product__c
            FROM PricebookEntry
            WHERE Id IN :pricebookEntryIds
        ]);

    Map<Id, Boolean> couponByLineItemId = new Map<Id, Boolean>();
    if (!lineItemIds.isEmpty()) {
        for (QuoteLineItem existingLine : [
            SELECT Id, PricebookEntry.Product2.Is_Coupon_Product__c
            FROM QuoteLineItem
            WHERE Id IN :lineItemIds
        ]) {
            couponByLineItemId.put(
                existingLine.Id,
                existingLine.PricebookEntry != null &&
                    existingLine.PricebookEntry.Product2 != null &&
                    existingLine.PricebookEntry.Product2.Is_Coupon_Product__c == true
            );
        }
    }

    for (QuoteLineItem line : Trigger.new) {
        PricebookEntry entry = line.PricebookEntryId == null ? null : pricebookEntriesById.get(line.PricebookEntryId);
        Boolean isCouponProduct =
            (entry != null && entry.Product2 != null && entry.Product2.Is_Coupon_Product__c == true) ||
            couponByLineItemId.get(line.Id) == true;
        if (isCouponProduct) {
            continue;
        }

        Decimal listPrice = line.ListPrice;
        if ((listPrice == null || listPrice <= 0) && line.PricebookEntryId != null) {
            listPrice = entry == null ? null : entry.UnitPrice;
        }

        if (listPrice == null || listPrice <= 0 || line.UnitPrice == null) {
            continue;
        }

        Decimal discount = line.Discount == null ? 0 : line.Discount;
        Decimal quantity = line.Quantity == null ? 1 : line.Quantity;
        Decimal contractPeriod = line.Contract_Period__c == null ? 1 : line.Contract_Period__c;
        Decimal netTotalPrice = line.UnitPrice * contractPeriod * quantity * (1 - (discount / 100));
        Decimal listPriceBaseline = listPrice * quantity;
        if (netTotalPrice < listPriceBaseline) {
            line.Discount.addError('Selling price after discount cannot be less than List Price.');
        }
    }
}