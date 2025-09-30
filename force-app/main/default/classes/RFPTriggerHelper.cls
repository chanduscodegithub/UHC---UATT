/****************************************************************** ***** 
Name: RFPTriggerHelper.cls 
Copyright © 2025 CRMIT Solutions Company Inc.  
====================================================== 
======================================================  
Purpose: This helper class drives the processing logic for RFP__c records based on selected flow modes—
*        StrategicOnly, StandardOnly, or Both. It orchestrates the invocation of strategic and standard
*        batch processors, prepares product blobs, and builds mapping between Opportunities and Strategic Questions. 
====================================================== 
======================================================  
History 
------- 
VERSION      AUTHOR                DATE                DETAIL              FEATURES/CSR/TTP  
1.0 -      CRMIT Solutions       23/06/2025      INITIAL DEVELOPMENT      Handle Trigger events

*********************************************************************
*/

public with sharing class RFPTriggerHelper {

    // Enum representing the modes in which RFPs can be processed.                                                            
    public enum RFPFlowMode {
                                StrategicOnly,
                                StandardOnly,
                                Both
                            }
    

    /**
     * Processes a list of RFP__c records according to the specified flow mode.
     * - For strategic flow, it invokes the SA_StrategyProcessor.
     * - For standard flow, it invokes SA_StandardBatchProcessor in different modes.
     *
     * @param rfpList  List of RFP__c records to process.
     * @param flowMode Enum specifying which processing flows to run.
     */
    public static void processRfpChunk(List<RFP__c> rfpList, RFPFlowMode flowMode, String reason) {
        List<Id> oppIdList = new List<Id>();
        Map<Id, Set<String>> oppToStrategicQNoMap = getOpportunityStrategyMap(rfpList);  //Extract Strategic Question Numbers, Helps us identify which RFP Q&As are strategic
        oppIdList.addAll(oppToStrategicQNoMap.keySet());
        Map<Id, Strategy_Memo__c> oppStrategyMemoMap = getStrategyMemoMap(oppIdList);      // Fetch Strategy Memo Data like people, Company Name as per RFP etc
        String blobOfAllActiveProducts = getAllActiveProductsAsBlob();
        
        if (flowMode == RFPFlowMode.StrategicOnly || flowMode == RFPFlowMode.Both) {
                SA_StrategyProcessor processor = new SA_StrategyProcessor();
                processor.processStrategicQuestions(rfpList, oppToStrategicQNoMap, oppStrategyMemoMap, reason, blobOfAllActiveProducts);  //May not require blobOfAllActiveProducts. need to discuss over it.
        }
        
        if (flowMode == RFPFlowMode.Both) {
            Database.executeBatch(new SA_StandardBatchProcessor(rfpList, oppStrategyMemoMap, blobOfAllActiveProducts, SA_StandardBatchProcessor.RunMode.Standard), 20); //May not require oppStrategyMemoMap. need to discuss over it.
        }

         if (flowMode == RFPFlowMode.StandardOnly) {
            Database.executeBatch(new SA_StandardBatchProcessor(rfpList, oppStrategyMemoMap, blobOfAllActiveProducts, SA_StandardBatchProcessor.RunMode.Strategic), 20);
         }

    }
    
    /**
     * Maps each Opportunity (Membership_Activity__c) to its associated set of Strategic Question Numbers.
     * @param rfpList List of RFP__c records whose Membership_Activity__c fields are extracted.
     * @return Map<Id, Set<String>> mapping Opportunity IDs to sets of strategic question numbers.
     */
    public static Map<Id, Set<String>> getOpportunityStrategyMap(List<RFP__c> rfpList) {
        Map<Id, Set<String>> maps = new Map<Id, Set<String>>();
        
        if (rfpList == null || rfpList.isEmpty()) {
            return maps;
        }
        
        Set<Id> oppIds = new Set<Id>();
        for (RFP__c r : rfpList) {
            if (r.Membership_Activity__c != null) {
                oppIds.add(r.Membership_Activity__c);
            }
        }
        
        if (!oppIds.isEmpty()) {
            for (Strategy_Memo__c memo : [SELECT Membership_Activity__c, Strategic_Question_No__c 
                                          FROM Strategy_Memo__c 
                                          WHERE Membership_Activity__c IN :oppIds]) 
                {
                    Set<String> questionNos = new Set<String>();
                    if (String.isNotBlank(memo.Strategic_Question_No__c)) {
                        for (String q : memo.Strategic_Question_No__c.split(',')) {
                            questionNos.add(q.trim());
                        }
                    }
                    maps.put(memo.Membership_Activity__c, questionNos);
                }
        }
        
        return maps;
    }
    
    
    /**
     * Retrieves Strategy_Memo__c records for the given list of Opportunity IDs.
     * @param oppIds List of Opportunity IDs (Membership_Activity__c).
     * @return Map<Id, Strategy_Memo__c> mapping Opportunity ID to Strategy Memo record.
     */
    public static Map<Id, Strategy_Memo__c> getStrategyMemoMap(List<Id> oppIds) {
        Map<Id, Strategy_Memo__c> oppMemoMap = new Map<Id, Strategy_Memo__c>();
        for(Strategy_Memo__c memo: [SELECT Id, Strategic_Question_No__c, People__c, Company_Name_as_per_RFP__c, Membership_Activity__c FROM Strategy_Memo__c WHERE Membership_Activity__c IN :oppIds]){
            oppMemoMap.put(memo.Membership_Activity__c , memo);
        }
        return oppMemoMap;
    }
    

    /**
     * Retrieves all active Product2 records and returns their names as a newline-separated string (blob).
     *
     * @return String containing all active product names joined with newline characters.
     */
    public static String getAllActiveProductsAsBlob() {
        List<String> names = new List<String>();
        for (Product2 p : [SELECT Name FROM Product2 WHERE IsActive = true]) {
            if (String.isNotBlank(p.Name)) names.add(p.Name.trim());
        }
        return String.join(names, '\n');
    }
    
    
}