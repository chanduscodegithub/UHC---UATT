/****************************************************************** ***** 
Name: RFPDocumentController 
Copyright © 2025 CRMIT Solutions Company Inc.  
====================================================== 
======================================================  
* Purpose      : (LWC) Visualforce controller for generating, sorting, and 
*                downloading RFP question-answer data as a document.
*                Includes logic to filter finalized/strategic responses,
*                and audit downloads. 
*                Used by Visualforce or Aura components to prepare
*                Smart Analyzer-style documents from RFP data.
======================================================  
History 
------- 
VERSION      AUTHOR                DATE                DETAIL              FEATURES/CSR/TTP  
1.0 -      CRMIT Solutions       23/06/2025      INITIAL DEVELOPMENT     

**********************************************************************/


public with sharing class RFPDocumentController {
    // Document Metadata
    public Id rfpId { get; set; }
    public String rfpName { get; set; }
    public String membershipActivityName { get; set; }
    public String primaryConsultant { get; set; }
    public String generatedByUserName { get; set; }
    public String generatedDateTime { get; set; }
    public String documentFileName { get; set; } // Property for the dynamic filename

    // Question Tracking
    public List<RFP_Question_And_Answer__c> questions { get; set; }
    public Integer totalCount { get; set; }
    public Integer finalizedCount { get; set; }
    public Integer notFinalizedCount { get; set; }
    public Integer totalStrategicQuestionsCount { get; set; }
    public Integer strategicFinalized {get; set; }
    public Integer strategicNotFinalized {get; set; }
    public Integer totalNonStrategicQuestionsCount { get; set; }
    public Integer nonStrategicFinalized {get; set;}
    public Integer nonStrategicNotFinalized {get; set;}


    // Download Options
    public Boolean isDownload { get; set; }
    public Boolean downloadOnlyFinalized { get; set; }
    public String questionFilterType { get; set; } // values: 'all', 'strategic', 'non-strategic'
	

    // Initializes the controller and prepares document content based on RFP Id
    public PageReference init() {
        try {
            // Get parameters from the URL
            rfpId = ApexPages.currentPage().getParameters().get('id');
            isDownload = Boolean.valueOf(ApexPages.currentPage().getParameters().get('download'));
            downloadOnlyFinalized = Boolean.valueOf(ApexPages.currentPage().getParameters().get('finalizedOnly'));
			questionFilterType = ApexPages.currentPage().getParameters().get('questionFilterType');

            // Retrieve RFP with related Membership Activity details
            RFP__c rfp = [SELECT Id, Name,
                                 Membership_Activity__r.Name,
                                 Membership_Activity__r.PrimaryConsultant__r.Name
                          FROM RFP__c
                          WHERE Id = :rfpId
                          LIMIT 1];

            // Set document header properties
            rfpName = rfp.Name;
            membershipActivityName = rfp.Membership_Activity__r?.Name;
            primaryConsultant = rfp.Membership_Activity__r?.PrimaryConsultant__r.Name;
            generatedByUserName = UserInfo.getName();
            generatedDateTime = DateTime.now().format('M/d/yyyy HH:mm');

            // --- CORRECTED LOGIC FOR DYNAMIC FILENAME ---
            // Default filename fallback in case no linked document is found or name is invalid
            String baseDocumentFileName = 'RFP_Answers_' + DateTime.newInstance(System.today(), Time.newInstance(0,0,0,0)).format('yyyyMMdd');

            // Step 1: Query ContentDocumentLink to get ContentDocumentIds
            Set<Id> contentDocumentIds = new Set<Id>();
            for (ContentDocumentLink cdl : [SELECT ContentDocumentId FROM ContentDocumentLink WHERE LinkedEntityId = :rfpId]) {
                contentDocumentIds.add(cdl.ContentDocumentId);
            }

            // Step 2: If we found linked ContentDocuments, query ContentVersion
            if (!contentDocumentIds.isEmpty()) {
                List<ContentVersion> latestLinkedCvs = [
                    SELECT Title, PathOnClient, CreatedDate
                    FROM ContentVersion
                    WHERE ContentDocumentId IN :contentDocumentIds // Use the collected IDs here
                    ORDER BY CreatedDate DESC, VersionNumber DESC // Order by version creation date, then version number
                    LIMIT 1
                ];

                if (!latestLinkedCvs.isEmpty()) {
                    ContentVersion cv = latestLinkedCvs[0];
                    String retrievedName;

                    // Prefer PathOnClient (original uploaded filename) if available, otherwise use Title
                    if (String.isNotBlank(cv.PathOnClient)) {
                        retrievedName = cv.PathOnClient;
                    } else {
                        retrievedName = cv.Title;
                    }

                    // Sanitize the filename for safe use in a file system
                    String baseName = retrievedName.substringBeforeLast('.');
                    if (String.isBlank(baseName) || baseName == retrievedName) {
                        baseName = retrievedName;
                    }

                    baseDocumentFileName = baseName.replaceAll('[^a-zA-Z0-9_\\- ]', '_').trim();
                    baseDocumentFileName = baseDocumentFileName.replace(' ', '_');

                    if (String.isBlank(baseDocumentFileName)) {
                        baseDocumentFileName = 'RFP_Answers_' + DateTime.newInstance(System.today(), Time.newInstance(0,0,0,0)).format('yyyyMMdd');
                    }
                    if (baseDocumentFileName.length() > 200) {
                        baseDocumentFileName = baseDocumentFileName.substring(0, 200);
                    }
                }
            }
            // Append "(generated by Smart Analyzer)" to the filename
            documentFileName = baseDocumentFileName +' ' + '(generated by Smart Analyzer)';
            // --- END CORRECTED LOGIC ---

            // Get question counts for display in the header
            //All questions count
            totalCount = [SELECT COUNT() FROM RFP_Question_And_Answer__c WHERE RFP__c = :rfpId and Tabular_Record__c =false ];
            finalizedCount = [SELECT COUNT() FROM RFP_Question_And_Answer__c
                              WHERE RFP__c = :rfpId AND IsFinalised__c = true];
            notFinalizedCount = totalCount - finalizedCount;

            //Strategic Questions Count
            //RFP__c rfpRecord = [SELECT Strategic_Questions_Count__c FROM RFP__c WHERE Id = :rfpId LIMIT 1];
            //totalStrategicQuestionsCount = (Integer)rfpRecord.Strategic_Questions_Count__c;
            totalStrategicQuestionsCount=[Select count() from RFP_Question_And_Answer__c where RFP__c= :rfpId and IsStrategicQuestion__c=true];
            strategicFinalized=[Select count() from RFP_Question_And_Answer__c where RFP__c= :rfpId and IsStrategicQuestion__c=true and IsFinalised__c =true ];
            strategicNotFinalized=totalStrategicQuestionsCount-strategicFinalized;

            //Non Strategic Questions Count
            totalNonStrategicQuestionsCount= totalCount-totalStrategicQuestionsCount;
            nonStrategicFinalized= [Select count() from RFP_Question_And_Answer__c where RFP__c= :rfpId and IsStrategicQuestion__c!=true and IsFinalised__c =true ];
            nonStrategicNotFinalized= totalNonStrategicQuestionsCount-nonStrategicFinalized ;


            // Build dynamic SOQL query for questions and answers
            String query = 'SELECT Id, RFP_Question_Number__c, RFP_Question__c, ' +
                           'Final_Answer__c, Proposal_Gateway_Response__c, IsFinalised__c ' + +
                           'FROM RFP_Question_And_Answer__c ' +
                           'WHERE RFP__c = :rfpId ';

            // Apply filter if only finalized questions are requested for download
            if(downloadOnlyFinalized) {
                query += 'AND IsFinalised__c = true ';
            }
            if (questionFilterType == 'strategic') {
                query += 'AND IsStrategicQuestion__c = true ';
            } else if (questionFilterType == 'non-strategic') {
                query += 'AND (IsStrategicQuestion__c = false OR IsStrategicQuestion__c = null) ';
            }  
            
                      

            // Execute the query; NO ORDER BY here, sorting will be done in Apex
            List<RFP_Question_And_Answer__c> fetchedQuestions = Database.query(query);

            // --- APEX SORTING LOGIC ---
            // Sort the fetched questions using the custom comparator for proper alphanumeric order
            fetchedQuestions.sort(new QuestionNumberComparator());
            questions = fetchedQuestions; // Assign the sorted list to the public property
            // --- END APEX SORTING LOGIC ---

            return null;
        } catch(Exception e) {
            ApexPages.addMessage(new ApexPages.Message(ApexPages.Severity.ERROR,
                'Error generating document: ' + e.getMessage()));
            return null;
        }
    }

    public class QuestionNumberComparator implements Comparator<RFP_Question_And_Answer__c> {
        public Integer compare(RFP_Question_And_Answer__c q1, RFP_Question_And_Answer__c q2) {
            // Get question numbers, trim whitespace, and handle nulls
            String num1 = q1.RFP_Question_Number__c != null ? q1.RFP_Question_Number__c.trim() : '';
            String num2 = q2.RFP_Question_Number__c != null ? q2.RFP_Question_Number__c.trim() : '';

            // Handle cases where one or both numbers might be empty
            if (String.isEmpty(num1) && String.isEmpty(num2)) return 0;
            if (String.isEmpty(num1)) return -1;
            if (String.isEmpty(num2)) return 1;

            // Split the question numbers into parts based on the dot delimiter
            List<String> parts1 = num1.split('\\.');
            List<String> parts2 = num2.split('\\.');

            // Determine the minimum number of parts to iterate through
            Integer minParts = Math.min(parts1.size(), parts2.size());

            // Compare each corresponding part
            for (Integer i = 0; i < minParts; i++) {
                Integer val1 = 0;
                Integer val2 = 0;
                Boolean isNumeric1 = true;
                Boolean isNumeric2 = true;

                // Attempt to convert parts to Integer for numeric comparison
                try {
                    val1 = Integer.valueOf(parts1[i]);
                } catch (Exception e) {
                    isNumeric1 = false;
                }
                try {
                    val2 = Integer.valueOf(parts2[i]);
                } catch (Exception e) {
                    isNumeric2 = false;
                }

                if (isNumeric1 && isNumeric2) {
                    // Both parts are numeric, compare numerically using operators
                    if (val1 < val2) return -1;
                    if (val1 > val2) return 1;
                } else if (!isNumeric1 && !isNumeric2) {
                    // Both parts are non-numeric, compare as strings
                    Integer stringCompareResult = parts1[i].compareTo(parts2[i]);
                    if (stringCompareResult != 0) {
                        return stringCompareResult;
                    }
                } else {
                    // One part is numeric, the other is not. Numeric usually sorts before non-numeric.
                    if (isNumeric1) return -1;
                    return 1;
                }
            }

            // If all common parts are equal, sort by the total number of parts (length).
            if (parts1.size() < parts2.size()) return -1;
            if (parts1.size() > parts2.size()) return 1;
            return 0;
        }
    }

    @AuraEnabled
    public static Map<String, Integer> getQuestionStats(Id rfpId) {
        Map<String, Integer> stats = new Map<String, Integer>{
            'totalCount' => 0,
            'finalizedCount' => 0,
            'notFinalizedCount' => 0,
            'totalStrategicQuestionsCount' => 0,
            'strategicFinalized' => 0,
            'strategicNotFinalized' => 0,
            'totalNonStrategicQuestionsCount'=> 0,
            'nonStrategicFinalized' => 0,
            'nonStrategicNotFinalized' => 0
        };

        try {
            stats.put('totalCount', [SELECT COUNT() FROM RFP_Question_And_Answer__c WHERE RFP__c = :rfpId and Tabular_Record__c =false]);
            stats.put('finalizedCount', [SELECT COUNT() FROM RFP_Question_And_Answer__c
                                         WHERE RFP__c = :rfpId AND IsFinalised__c = true]);
            stats.put('notFinalizedCount', stats.get('totalCount') - stats.get('finalizedCount'));

            stats.put('totalStrategicQuestionsCount', [Select count() from RFP_Question_And_Answer__c where RFP__c= :rfpId and IsStrategicQuestion__c=true]);
            stats.put('strategicFinalized', [Select count() from RFP_Question_And_Answer__c where RFP__c= :rfpId and IsStrategicQuestion__c=true and IsFinalised__c =true ]);
            stats.put('strategicNotFinalized', stats.get('totalStrategicQuestionsCount')-stats.get('strategicFinalized'));

            stats.put('totalNonStrategicQuestionsCount', stats.get('totalCount') - stats.get('totalStrategicQuestionsCount'));
            stats.put('nonStrategicFinalized', [Select count() from RFP_Question_And_Answer__c where RFP__c= :rfpId and IsStrategicQuestion__c!=true and IsFinalised__c =true ]);
            stats.put('nonStrategicNotFinalized', stats.get('totalNonStrategicQuestionsCount') - stats.get('nonStrategicFinalized'));

    
        } catch(Exception e) {
            // System.debug(LoggingLevel.ERROR, 'Error getting stats: ' + e.getMessage());
        }

        return stats;
    }
    	@AuraEnabled
        public static void downloadAudit(String downloadType, Integer numberOfQuestions,Id rfpId) {
        RFP_Download_Audit__c audit = new RFP_Download_Audit__c();
        audit.Download_Option__c = downloadType;
        audit.RFP__c = rfpId;
        //audit.Number_of_Questions__c = numberOfQuestions;
        //audit.User = UserInfo.getUserId();
        insert AS USER audit;
    }
}