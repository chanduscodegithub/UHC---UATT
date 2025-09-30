/****************************************************************** ***** 
Name: SA_StrategyProcessor 
Copyright © 2025 CRMIT Solutions Company Inc.  
====================================================== 
======================================================  
* Purpose      : Responsible for identifying and processing strategic questions from RFP.
*                Integrates with LLM services to fetch AI-generated feedback for strategic content,
*                and logs results or errors accordingly. It also sends user/admin email notifications
*                based on success/failure outcomes.
======================================================  
History 
------- 
VERSION      AUTHOR                DATE                DETAIL              FEATURES/CSR/TTP  
1.0 -      CRMIT Solutions       23/06/2025      INITIAL DEVELOPMENT     

**********************************************************************/

public with sharing class SA_StrategyProcessor {

    private Map<Id, Integer> rfpSuccessCount = new Map<Id, Integer>();
    private Map<Id, Integer> rfpFailureCount = new Map<Id, Integer>();

    /**
     * Main entry point to process strategic RFP questions. Identifies strategic questions,
     * marks them, sends to LLM for feedback, and sends summary emails to users.
     *
     * @param rfpList              List of RFP__c records to process.
     * @param opportunityStrategyMap  Map linking Opportunity ID to their Strategic Question Numbers.
     * @param strategyMemoMap      Map linking Opportunity ID to their corresponding Strategy_Memo__c.
     * @param reason               Processing reason (used in feedback).
     * @param productBlob          Newline-separated active product names passed to LLM as context.
     */
    public void processStrategicQuestions(List<RFP__c> rfpList,Map<Id, Set<String>> opportunityStrategyMap, Map<Id, Strategy_Memo__c> strategyMemoMap, String reason, String productBlob) {

        Set<String> allStrategicQuestionNumbers = new Set<String>();
        for (Set<String> numbers : opportunityStrategyMap.values()) {
            allStrategicQuestionNumbers.addAll(numbers);
        }

       List<RFP_Question_And_Answer__c> potentialStrategics;
        try {
            potentialStrategics = [
                SELECT Id, RFP__c, RFP_Question_Number__c, RFP_Question__c, Proposal_Gateway_Response__c, IsStrategicQuestion__c,RFP__r.Membership_Activity__c
                FROM RFP_Question_And_Answer__c
                WHERE RFP__c IN :rfpList
                AND RFP_Question_Number__c IN :allStrategicQuestionNumbers
            ];
        } catch (Exception e) {
            SA_StrategyUtils.createErrorLog('SOQL Failure', e.getMessage(), 'Fetching strategic questions', null, null);
            return;
        }

        Map<String, List<String>> rfpToQuestionsMap = new Map<String, List<String>>();
        Map<String, String> rfpToOpportunityMap = new Map<String, String>();
        List<RFP_Question_And_Answer__c> qnaToUpdate = new List<RFP_Question_And_Answer__c>();

        for (RFP_Question_And_Answer__c q : potentialStrategics) {
            RFP_Question_And_Answer__c qandA = new RFP_Question_And_Answer__c (); 
            Id oppId = q.RFP__r.Membership_Activity__c;
            Set<String> expectedNumbers = opportunityStrategyMap.get(oppId);
            if (expectedNumbers != null && expectedNumbers.contains(q.RFP_Question_Number__c)) {
                qandA.Id = q.Id;
                qandA.IsStrategicQuestion__c = true;
                qnaToUpdate.add(qandA);

                if (!rfpToQuestionsMap.containsKey(q.RFP__c)) {
                    rfpToQuestionsMap.put(q.RFP__c, new List<String>());
                }

                String formatted =
                    //'Strategy_Record_Id: ' + q.Id + '\n' +
                    'Question Number: ' + q.RFP_Question_Number__c + '\n' +
                    'RFP_Question: ' + q.RFP_Question__c + '\n' +
                    'Proposal_Gateway_Response: ' + q.Proposal_Gateway_Response__c + '\n';

                rfpToQuestionsMap.get(q.RFP__c).add(formatted);
                rfpToOpportunityMap.put(q.RFP__c, oppId);
            }
        }

        // Mark strategic questions in DB
        try {
            if (!qnaToUpdate.isEmpty()) {
                 update AS USER qnaToUpdate;
                //update qnaToUpdate;
            }
        } catch (Exception e) {
                    SA_StrategyUtils.createErrorLog('Update Failure', e.getMessage(), 'Updating IsStrategicQuestion__c', null, null);
        }

        // Prepare feedback input and call LLM
        List<Strategic_Questions_Feedback__c> feedbacks = new List<Strategic_Questions_Feedback__c>();

        for (String rfpId : rfpToQuestionsMap.keySet()) {
            try {
            Id oppId = rfpToOpportunityMap.get(rfpId);
            Strategy_Memo__c memo = strategyMemoMap.get(rfpToOpportunityMap.get(rfpId));

            Map<String, String> input = new Map<String, String>();
            input.put('Input:RFP_Question_and_Answer', String.join(rfpToQuestionsMap.get(rfpId), '\n\n'));
            input.put('Input:Strategy_Memo_Input', memo.Id);

            String jsonResponse = SA_StrategyUtils.processRecordWithRetries(input, 'RFP_Component_2_Strategic_Questions_Review');

            if (String.isNotBlank(jsonResponse)) {               
                feedbacks.add(SA_StrategyUtils.getStrategicQuestionFeedback(jsonResponse, rfpId, memo, reason));
                increment(rfpSuccessCount, rfpId);
            } else {
                 SA_StrategyUtils.createErrorLog('Empty LLM Response','LLM returned null/empty response for RFP ID: ' + rfpId,JSON.serialize(input),null, rfpId);
                increment(rfpFailureCount, rfpId);
            }
             } catch (Exception e) {
                SA_StrategyUtils.createErrorLog('LLM Processing Error', e.getMessage(), 'RFP: ' + rfpId, null, rfpId);
                increment(rfpFailureCount, rfpId);
            }
        }

        // Save feedback
        try {
            if (!feedbacks.isEmpty()) {
                insert AS USER feedbacks;
            }
        } catch (Exception e) {
            SA_StrategyUtils.createErrorLog('Insert Feedback Error', e.getMessage(), 'Feedback List Size: ' + feedbacks.size(), null, null);
        }
        

        // Send email summaries to users/admins
        for (RFP__c rfp : rfpList) {
            try {
                if (!rfpSuccessCount.containsKey(rfp.Id) && !rfpFailureCount.containsKey(rfp.Id)) {
                    continue;
                    }
                RFPEmailService.EmailContext ctx = new RFPEmailService.EmailContext(rfp.Id);

                Integer success = rfpSuccessCount.containsKey(rfp.Id) ? rfpSuccessCount.get(rfp.Id) : 0;
                Integer failure = rfpFailureCount.containsKey(rfp.Id) ? rfpFailureCount.get(rfp.Id) : 0;

                if (failure == 0) {
                    String subject = 'Strategy Points Processed – Review and Proceed with AI Response Generation -' + rfp.Name;
                    String body = 'The uploaded RFP questions have been successfully processed. Strategy-related questions have been identified, and AI-generated feedback on strategy points is now available for your review.<br/><br/>' +
                                  'Please review the feedback, make any necessary modifications, and proceed with generating the AI responses for the strategy questions. <br/><br/>' +
                                  'You can access the corresponding RFP record below:'; 
                   ctx.totalQuestions = rfpToQuestionsMap.containsKey(rfp.Id)
                                        ? rfpToQuestionsMap.get(rfp.Id).size()
                                        : 0;
                    RFPEmailService.sendSuccessEmail(ctx, subject, body, Label.RFP_Emails.split(','));
                } else {
                    String adminSubject = 'Strategy Points Feedback Processing Error -' + rfp.Name + ' - Action Required';
                    String userSubject = 'Strategy Points Feedback Processing Error - ' + rfp.Name;
                    RFPEmailService.sendErrorEmails(ctx, adminSubject, userSubject, 'AI-generated feedback on strategy points');
                }
            } catch (Exception e) {
                 SA_StrategyUtils.createErrorLog('Email Send Error',e.getMessage(),'RFP: ' + rfp.Id,null,rfp.Id);
            }
        }
    }

    /**
     * Helper to increment map counters for RFP success/failure counts.
     * @param maps The map to update.
     * @param key  The RFP ID.
     */
    private void increment(Map<Id, Integer> maps, Id key) {
        if (!maps.containsKey(key)) maps.put(key, 1);
        else maps.put(key, maps.get(key) + 1);
    }

}