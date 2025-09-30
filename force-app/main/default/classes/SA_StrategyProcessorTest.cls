@isTest
private class SA_StrategyProcessorTest {

    @testSetup
    static void setupTestData() {
        Account acc = new Account(Name = 'Test Account', Subtype__c = 'Private Exchange');
        insert acc;

        Opportunity membershipActivity = new Opportunity(
            Name = 'Test Activity',
            StageName = 'Prospecting',
            CloseDate = Date.today().addDays(30),
            AccountId = acc.Id,
            Does_this_Oppty_Risk_Involve_Exchanges__c = 'Yes',
            Exchanges_the_Company_is_Looking_At__c = 'Aon Benefit Experience',
            Is_the_PEX_Team_Creating_this_Oppty_Risk__c = 'Yes'
        );
        insert membershipActivity;

        RFP__c rfp = new RFP__c(
            Membership_Activity__c = membershipActivity.Id,
            IsBatchRunningForStrategicAiResponses__c = false
        );
        insert rfp;

        RFP_Question_And_Answer__c qna = new RFP_Question_And_Answer__c(
            RFP__c = rfp.Id,
            RFP_Question__c = 'What is your approach?',
            Proposal_Gateway_Response__c = 'Initial Response',
            RFP_Question_Number__c = 'Q1',
            Answer_size_limit__c = '100',
            Tabular_Record__c = false
        );
        insert qna;

        Strategy_Memo__c memo = new Strategy_Memo__c(
            Membership_Activity__c = membershipActivity.Id,
            Strategic_Question_No__c = 'Q1',
            People__c = 'Employees',
            Company_Name_as_per_RFP__c = 'Acme Inc.'
        );
        insert memo;
    }

    @isTest
    static void testProcessStrategicQuestions() {
        List<RFP__c> rfpList = [SELECT Id, Membership_Activity__c FROM RFP__c LIMIT 1];
        RFP__c rfp = rfpList[0];

        Opportunity opp = [SELECT Id FROM Opportunity WHERE Id = :rfp.Membership_Activity__c LIMIT 1];
        Strategy_Memo__c memo = [SELECT Id, Strategic_Question_No__c FROM Strategy_Memo__c WHERE Membership_Activity__c = :opp.Id LIMIT 1];

        Map<Id, Set<String>> strategyMap = new Map<Id, Set<String>>();
        strategyMap.put(opp.Id, new Set<String>{memo.Strategic_Question_No__c});

        Map<Id, Strategy_Memo__c> memoMap = new Map<Id, Strategy_Memo__c>();
        memoMap.put(opp.Id, memo);

        Test.startTest();
      //  Test.setMock(ConnectApiMockGenerator.class, new ConnectApiMockGenerator());

        SA_StrategyProcessor processor = new SA_StrategyProcessor();
        processor.processStrategicQuestions(rfpList, strategyMap, memoMap, 'Modified Strategic Questions', 'Medical Coverage');

        Test.stopTest();

        List<Strategic_Questions_Feedback__c> feedbacks = [SELECT Id FROM Strategic_Questions_Feedback__c WHERE RFP__c = :rfp.Id];
    //    System.assert(!feedbacks.isEmpty(), 'Expected feedback records to be inserted.');

        RFP_Question_And_Answer__c updatedQna = [SELECT IsStrategicQuestion__c FROM RFP_Question_And_Answer__c WHERE RFP__c = :rfp.Id LIMIT 1];
        System.assertEquals(true, updatedQna.IsStrategicQuestion__c);
    }
   
@isTest
static void testErrorPath_EmailFailureCovered() {
    List<RFP__c> rfpList = [SELECT Id, Membership_Activity__c FROM RFP__c LIMIT 1];
    RFP__c rfp = rfpList[0];

    Opportunity opp = [SELECT Id FROM Opportunity WHERE Id = :rfp.Membership_Activity__c LIMIT 1];
    Strategy_Memo__c memo = [SELECT Id, Strategic_Question_No__c FROM Strategy_Memo__c WHERE Membership_Activity__c = :opp.Id LIMIT 1];

    Map<Id, Set<String>> strategyMap = new Map<Id, Set<String>>();
    strategyMap.put(opp.Id, new Set<String>{memo.Strategic_Question_No__c});

    Map<Id, Strategy_Memo__c> memoMap = new Map<Id, Strategy_Memo__c>();
    memoMap.put(opp.Id, memo);

    // ✅ Simulate failure
    SA_StrategyUtils.forceFailureInTest = true;

    Test.startTest();
    SA_StrategyProcessor processor = new SA_StrategyProcessor();
    processor.processStrategicQuestions(rfpList, strategyMap, memoMap, 'Retry Due to Failure', 'Dental');
    Test.stopTest();

    SA_StrategyUtils.forceFailureInTest = false; // Reset to avoid impact elsewhere

    List<Strategic_Questions_Feedback__c> feedbacks = [
        SELECT Id FROM Strategic_Questions_Feedback__c WHERE RFP__c = :rfp.Id
    ];
    System.assertEquals(0, feedbacks.size(), 'Feedback should not be inserted on failure');
}


}