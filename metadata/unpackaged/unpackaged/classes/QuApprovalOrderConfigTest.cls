@IsTest
private class QuApprovalOrderConfigTest {
    @IsTest
    static void parseApprovalOrderTrimsAndDeduplicatesPersonas() {
        List<String> personas = QuApprovalOrderConfig.parseApprovalOrder(
            ' Solution Architect, VP DC Ops, VP Sales, VP Sales, Finance '
        );

        System.assertEquals(4, personas.size(), 'Duplicate personas should be ignored.');
        System.assertEquals('Solution Architect', personas[0]);
        System.assertEquals('VP DC Ops', personas[1]);
        System.assertEquals('VP Sales', personas[2]);
        System.assertEquals('Finance', personas[3]);
    }

    @IsTest
    static void getSequenceUsesConfiguredOrFallbackValues() {
        Test.startTest();
        Integer solutionArchitectSequence = QuApprovalOrderConfig.getSequence('Solution Architect', 10);
        Integer fallbackSequence = QuApprovalOrderConfig.getSequence('Unknown Persona', 123);
        Integer nullFallbackSequence = QuApprovalOrderConfig.getSequence('Unknown Persona', null);
        Test.stopTest();

        System.assertNotEquals(null, solutionArchitectSequence, 'Configured or fallback sequence should be returned.');
        System.assertEquals(123, fallbackSequence, 'Unknown persona should use the metadata rule fallback.');
        System.assertEquals(9990, nullFallbackSequence, 'Unknown persona without fallback should go to the end.');
    }
}