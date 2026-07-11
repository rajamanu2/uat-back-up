@IsTest
private class BrowseCatalogControllerTest {
    @IsTest
    static void returnsProductsAndBundleConfiguration() {
        Product2 bundle = new Product2(
            Name = 'Browse Test Bundle',
            Product_Type__c = 'Bundle',
            UPC_L1__c = 'Data Center',
            UPC_L2__c = 'Network',
            UPC_L3__c = 'Connectivity',
            UPC_L4__c = 'Bundle',
            IsActive = true
        );
        insert bundle;

        Product2 child = new Product2(
            Name = 'Browse Test Child',
            Product_Type__c = 'Standalone',
            Parent_Product__c = bundle.Id,
            UPC_L1__c = 'Data Center',
            UPC_L2__c = 'Network',
            UPC_L3__c = 'Connectivity',
            UPC_L4__c = 'Child',
            IsActive = true
        );
        insert child;

        Product_Group__c groupRecord = new Product_Group__c(
            Name = 'Browse Test Group',
            Bundle_Product__c = bundle.Id,
            Sequence__c = 1
        );
        insert groupRecord;

        insert new Product_to_Product_Relation__c(
            Parent_Product__c = bundle.Id,
            Child_Product__c = child.Id,
            Product_Group__c = groupRecord.Id
        );

        Test.startTest();
        List<BrowseCatalogController.ProductWrapper> products = BrowseCatalogController.getProducts();
        BrowseCatalogController.BundleConfigWrapper config =
            BrowseCatalogController.getBundleConfiguration(bundle.Id);
        Test.stopTest();

        Boolean foundBundle = false;
        for (BrowseCatalogController.ProductWrapper product : products) {
            if (product.id == bundle.Id) {
                foundBundle = true;
                System.assertEquals('Bundle', product.productType);
            }
        }

        System.assertEquals(true, foundBundle, 'Expected active bundle in browse results.');
        System.assertEquals(bundle.Id, config.productId);
        System.assertEquals(1, config.groups.size());
        System.assertEquals(1, config.groups[0].items.size());
        System.assertEquals(child.Id, config.groups[0].items[0].childProductId);
    }
}