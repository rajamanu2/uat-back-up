public with sharing class BrowseCatalogController {
    /**
     * Get all standalone and bundle products
     * @return List of products with product type
     */
    @AuraEnabled(cacheable=true)
    public static List<ProductWrapper> getProducts() {
        // Check CRUD permission
        if (!Schema.sObjectType.Product2.isAccessible()) {
            throw new AuraHandledException('You do not have permission to access Product2 records');
        }
        if (
            !Schema.sObjectType.Product2.fields.Name.isAccessible() ||
            !Schema.sObjectType.Product2.fields.Product_Type__c.isAccessible()
        ) {
            throw new AuraHandledException('You do not have permission to access product catalog fields');
        }

        List<ProductWrapper> products = new List<ProductWrapper>();
        
        List<Product2> productList = [
            SELECT Id, Name, Product_Type__c, UPC_L1__c, UPC_L2__c, UPC_L3__c, UPC_L4__c, Data_Centers__c
            FROM Product2
            WHERE Product_Type__c IN ('Standalone', 'Bundle')
                AND IsActive = true
                AND (
                    ProductCode = null
                    OR ProductCode != :Label.Custom_Line_Item_Product_Code
                )
            ORDER BY Name ASC
        ];

        for (Product2 product : productList) {
            ProductWrapper wrapper = new ProductWrapper();
            wrapper.id = product.Id;
            wrapper.name = product.Name;
            wrapper.productType = product.Product_Type__c;
            wrapper.price = 0; // Default price - can be extended with PricebookEntry later
            wrapper.unit = 'Each'; // Default unit
            wrapper.category = 'All'; // Default category
            wrapper.upcL1 = getAccessibleString(product, Product2.UPC_L1__c);
            wrapper.upcL2 = getAccessibleString(product, Product2.UPC_L2__c);
            wrapper.upcL3 = getAccessibleString(product, Product2.UPC_L3__c);
            wrapper.upcL4 = getAccessibleString(product, Product2.UPC_L4__c);
            wrapper.allowedDataCenters = product.Data_Centers__c;
            products.add(wrapper);
        }

        return products;
    }

    private static String getAccessibleString(SObject record, SObjectField fieldToken) {
        if (!fieldToken.getDescribe().isAccessible()) {
            return null;
        }
        Object value = record.get(fieldToken);
        return value == null ? null : String.valueOf(value);
    }

    /**
     * Get bundle configuration (groups and child products)
     * @param bundleProductId - The parent bundle product ID
     * @return Bundle configuration with groups and items
     */
    @AuraEnabled(cacheable=true)
    public static BundleConfigWrapper getBundleConfiguration(Id bundleProductId) {
        // Check CRUD permissions
        if (!Schema.sObjectType.Product2.isAccessible()) {
            throw new AuraHandledException('You do not have permission to access Product2 records');
        }
        if (!Schema.sObjectType.Product_Group__c.isAccessible()) {
            throw new AuraHandledException('You do not have permission to access Product Group records');
        }
        if (!Schema.sObjectType.Product_to_Product_Relation__c.isAccessible()) {
            throw new AuraHandledException('You do not have permission to access Product to Product Relation records');
        }

        BundleConfigWrapper config = new BundleConfigWrapper();
        
        // Get product details
        Product2 product = [
            SELECT Id, Name, Product_Type__c
            FROM Product2
            WHERE Id = :bundleProductId AND Product_Type__c = 'Bundle'
            LIMIT 1
        ];
        
        if (product == null) {
            throw new AuraHandledException('Bundle product not found');
        }
        
        config.productId = product.Id;
        config.productName = product.Name;
        config.productType = product.Product_Type__c;
        config.groups = new List<GroupWrapper>();
        
        List<Product_Group__c> groups = getBundleGroups(bundleProductId);
        Map<Id, List<Product_to_Product_Relation__c>> relationsByGroupId =
            getRelationsByGroupId(bundleProductId, groups);
        
        for (Product_Group__c grp : groups) {
            GroupWrapper groupWrapper = new GroupWrapper();
            groupWrapper.id = grp.Id;
            groupWrapper.groupName = grp.Name;
            groupWrapper.productName =
                grp.Bundle_Product__r != null
                    ? grp.Bundle_Product__r.Name
                    : product.Name;
            groupWrapper.sequence = grp.Sequence__c;
            groupWrapper.items = new List<BundleItemWrapper>();
            
            List<Product_to_Product_Relation__c> relations =
                relationsByGroupId.containsKey(grp.Id)
                    ? relationsByGroupId.get(grp.Id)
                    : new List<Product_to_Product_Relation__c>();

            for (Product_to_Product_Relation__c relation : relations) {
                BundleItemWrapper itemWrapper = new BundleItemWrapper();
                itemWrapper.id = relation.Id;
                itemWrapper.itemName = relation.Name;
                itemWrapper.childProductId = relation.Child_Product__c;
                itemWrapper.childProductName = relation.Child_Product__r.Name;
                itemWrapper.allowedDataCenters = relation.Child_Product__r.Data_Centers__c;
                itemWrapper.defaultQuantity = 1; // Default quantity
                itemWrapper.sequence = 0;
                groupWrapper.items.add(itemWrapper);
            }
            
            config.groups.add(groupWrapper);
        }
        
        return config;
    }

    private static List<Product_Group__c> getBundleGroups(Id bundleProductId) {
        return [
            SELECT Id, Name, Sequence__c, Bundle_Product__c, Bundle_Product__r.Name
            FROM Product_Group__c
            WHERE Bundle_Product__c = :bundleProductId
            ORDER BY Sequence__c ASC NULLS LAST, Name ASC
        ];
    }

    private static Map<Id, List<Product_to_Product_Relation__c>> getRelationsByGroupId(
        Id bundleProductId,
        List<Product_Group__c> groups
    ) {
        Map<Id, List<Product_to_Product_Relation__c>> relationsByGroupId =
            new Map<Id, List<Product_to_Product_Relation__c>>();
        Set<Id> groupIds = new Set<Id>();
        for (Product_Group__c grp : groups) {
            groupIds.add(grp.Id);
            relationsByGroupId.put(grp.Id, new List<Product_to_Product_Relation__c>());
        }

        if (groupIds.isEmpty()) {
            return relationsByGroupId;
        }

        List<Product_to_Product_Relation__c> relations = [
            SELECT Id, Name, Parent_Product__c, Product_Group__c, Child_Product__c,
                Child_Product__r.Name, Child_Product__r.Data_Centers__c
            FROM Product_to_Product_Relation__c
            WHERE Product_Group__c IN :groupIds
                AND Parent_Product__c = :bundleProductId
            ORDER BY Name ASC
        ];

        for (Product_to_Product_Relation__c relation : relations) {
            if (!relationsByGroupId.containsKey(relation.Product_Group__c)) {
                relationsByGroupId.put(relation.Product_Group__c, new List<Product_to_Product_Relation__c>());
            }
            relationsByGroupId.get(relation.Product_Group__c).add(relation);
        }

        return relationsByGroupId;
    }

    // Wrapper Classes
    public class ProductWrapper {
        @AuraEnabled public Id id { get; set; }
        @AuraEnabled public String name { get; set; }
        @AuraEnabled public String productType { get; set; }
        @AuraEnabled public Decimal price { get; set; }
        @AuraEnabled public String unit { get; set; }
        @AuraEnabled public String category { get; set; }
        @AuraEnabled public String upcL1 { get; set; }
        @AuraEnabled public String upcL2 { get; set; }
        @AuraEnabled public String upcL3 { get; set; }
        @AuraEnabled public String upcL4 { get; set; }
        @AuraEnabled public String allowedDataCenters { get; set; }
    }

    public class BundleConfigWrapper {
        @AuraEnabled public Id productId { get; set; }
        @AuraEnabled public String productName { get; set; }
        @AuraEnabled public String productType { get; set; }
        @AuraEnabled public List<GroupWrapper> groups { get; set; }
    }

    public class GroupWrapper {
        @AuraEnabled public Id id { get; set; }
        @AuraEnabled public String groupName { get; set; }
        @AuraEnabled public String productName { get; set; }
        @AuraEnabled public Decimal sequence { get; set; }
        @AuraEnabled public List<BundleItemWrapper> items { get; set; }
    }

    public class BundleItemWrapper {
        @AuraEnabled public Id id { get; set; }
        @AuraEnabled public String itemName { get; set; }
        @AuraEnabled public Id childProductId { get; set; }
        @AuraEnabled public String childProductName { get; set; }
        @AuraEnabled public String allowedDataCenters { get; set; }
        @AuraEnabled public Integer defaultQuantity { get; set; }
        @AuraEnabled public Decimal sequence { get; set; }
    }
}