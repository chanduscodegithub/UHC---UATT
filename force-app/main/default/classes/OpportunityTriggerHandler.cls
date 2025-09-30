public class OpportunityTriggerHandler {
   
    public static void populateSalesDebriefOnBeforeUpdate(List<Opportunity> newList, Map<Id,Opportunity> oldMap){
        system.debug('OPP Trigger fired');
        Id oppRecordTypeId = Schema.SObjectType.Opportunity.getRecordTypeInfosByName().get('CD Membership Activity (Prospect or Aggregator)').getRecordTypeId();
        Id equityHealthCareId = System.Label.Equity_Healthcare_Aggregator;//[Select id from Account where name = 'Equity Healthcare' AND RecordType.Name = 'Aggregator'][0].Id; //Querying Equity Healthcare as Lookup fields will not come in trigger
        List<Opportunity> medOppList = new List<Opportunity>();
        Set<Id> specialtyOppIdSet = new Set<Id>();
        List<OpportunityLineItem> specialtyOliList = new List<OpportunityLineItem>();
        Set<Id> eligibleSpecialtyOppId = new Set<Id>();
        
        for(Opportunity opp:newList){
            if(opp.RecordTypeId == oppRecordTypeId && opp.Product_Type_Involved_in_Opp__c != null){
                if(opp.Product_Type_Involved_in_Opp__c.contains('Medical')){
                    medOppList.add(opp);
                }
                else if(!opp.Product_Type_Involved_in_Opp__c.contains('Medical') && (opp.Product_Type_Involved_in_Opp__c.contains('Vision') || opp.Product_Type_Involved_in_Opp__c.contains('Dental') || opp.Product_Type_Involved_in_Opp__c.contains('Other Buy Up Programs'))){
                    specialtyOppIdSet.add(opp.Id);
                }
            }
        }
        
        if(medOppList.size() > 0){
            for(Opportunity opp:medOppList){
                if((opp.Disposition_Medical__c == 'Sold' || opp.Disposition_Medical__c == 'Lost: Finalist' || opp.Disposition_Medical__c == 'Lost: Non-Finalist')
                   && (opp.Aggregator_Involved_in_the_Oppty_Risk__c != equityHealthCareId && opp.Membership_Activity_Type__c != 'Private Exchange')){
                       opp.Sales_Debrief__c = 'Comprehensive Medical';
                   }
                else{
                    system.debug('medical else');
                    specialtyOppIdSet.add(opp.Id);
                    opp.Sales_Debrief__c = '';
                }
            }
        }
        
        specialtyOliList = [SELECT id,name,OpportunityId,Disposition_Other_Buy_Up_Programs__c,Opportunity.Disposition_Dental__c,Opportunity.Disposition_Vision__c,Estimated_Additional_New_Members__c,Opportunity.WillThrBeaRFP__c,Opportunity.Sales_Debrief__c
                            FROM OpportunityLineItem
                            WHERE OpportunityId IN:specialtyOppIdSet AND Opportunity.Aggregator_Involved_in_the_Oppty_Risk__r.Name != 'Equity Healthcare' AND Opportunity.Membership_Activity_Type__c != 'Private Exchange'
                            AND((((Product_Line__c = 'Dental' AND Product2.Family = 'Specialty Products' AND Opportunity.Disposition_Dental__c IN ('Sold', 'Lost: Finalist', 'Lost: Non-Finalist')) 
                                  OR (Product_Line__c = 'Vision' AND Product2.Family = 'Specialty Products' AND Opportunity.Disposition_Vision__c IN ('Sold', 'Lost: Finalist', 'Lost: Non-Finalist')))
                                 AND (Opportunity.WillThrBeaRFP__c IN ('Yes, RFP is Certain', 'Yes, RFP is Likely') 
                                      OR Net_Results__c != 0 OR (Estimated_Additional_New_Members__c > 0 AND Net_Results__c = 0)))
                                OR((Product_Line__c = 'Other' AND Product2.Family = 'Specialty Products' AND Disposition_Other_Buy_Up_Programs__c IN ('Sold', 'Lost: Finalist', 'Lost: Non-Finalist'))
                                   AND (Opportunity.WillThrBeaRFP__c IN ('Yes, RFP is Certain', 'Yes, RFP is Likely')
                                        OR Net_Results__c != 0 OR (Estimated_Additional_New_Members__c > 0 AND Net_Results__c = 0))))];
        
        system.debug('specialtyOliList '+specialtyOliList);
        
        if(specialtyOliList.size() > 0){
            for(OpportunityLineItem oli:specialtyOliList){
                eligibleSpecialtyOppId.add(oli.OpportunityId);
            }
            
            for(Opportunity opp:newList){
                if(eligibleSpecialtyOppId.contains(opp.Id) && opp.Sales_Debrief__c != 'Comprehensive Medical'){
                    opp.Sales_Debrief__c = 'Specialty Only';
                }
            }
        }
        else{
            system.debug('inside specialty else');
            for(Opportunity opp:newList){
                if(!medOppList.contains(opp)){
                    system.debug('opp.RecordTypeId - '+opp.RecordTypeId);
                    system.debug('oppRecordTypeId - '+oppRecordTypeId);
                    if(opp.RecordTypeId == oppRecordTypeId){
                        system.debug('inside specialty inner if '+opp.Name);
                        opp.Sales_Debrief__c = '';
                    }
                }
            }
        }
    }
}