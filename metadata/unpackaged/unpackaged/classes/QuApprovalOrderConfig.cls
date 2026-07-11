public with sharing class QuApprovalOrderConfig {
    private static final Integer SEQUENCE_STEP = 10;
    private static Map<String, Integer> sequenceByPersona;

    public static Integer getSequence(String persona, Decimal fallbackSequence) {
        Map<String, Integer> configuredSequences = getSequenceByPersona();
        String key = normalize(persona);
        if (configuredSequences.containsKey(key)) {
            return configuredSequences.get(key);
        }
        return fallbackSequence == null ? 9990 : Integer.valueOf(fallbackSequence);
    }

    private static Map<String, Integer> getSequenceByPersona() {
        if (sequenceByPersona != null) {
            return sequenceByPersona;
        }

        sequenceByPersona = new Map<String, Integer>();
        List<Qu_Approval_Order__mdt> configs = [
            SELECT Approval_Order__c
            FROM Qu_Approval_Order__mdt
            WHERE Active__c = true
            ORDER BY MasterLabel ASC
            LIMIT 1
        ];

        if (configs.isEmpty() || String.isBlank(configs[0].Approval_Order__c)) {
            return sequenceByPersona;
        }

        Integer sequence = SEQUENCE_STEP;
        for (String persona : parseApprovalOrder(configs[0].Approval_Order__c)) {
            sequenceByPersona.put(normalize(persona), sequence);
            sequence += SEQUENCE_STEP;
        }
        return sequenceByPersona;
    }

    @TestVisible
    private static List<String> parseApprovalOrder(String approvalOrder) {
        List<String> personas = new List<String>();
        Set<String> seen = new Set<String>();
        if (String.isBlank(approvalOrder)) {
            return personas;
        }

        for (String rawPersona : approvalOrder.split(',')) {
            String persona = rawPersona == null ? null : rawPersona.trim();
            String key = normalize(persona);
            if (!String.isBlank(persona) && !seen.contains(key)) {
                personas.add(persona);
                seen.add(key);
            }
        }
        return personas;
    }

    private static String normalize(String value) {
        return String.isBlank(value) ? '' : value.trim().toLowerCase();
    }
}