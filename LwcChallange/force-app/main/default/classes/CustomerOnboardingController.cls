/**
 * CustomerOnboardingController
 * Apex controller for GSTIN Search & Onboarding Wizard
 *
 * - searchAccount(gstin): returns matching Account fields
 * - onboardCustomer(request): creates Account and primary Contact from OnboardRequest
 *
 * Security/Standards:
 * - with sharing to respect org sharing
 * - Queries and DML run in USER_MODE
 * - Database methods with error handling
 * - Return early pattern
 * - AuraHandledException surfaced to LWC for user-friendly errors
 */
public with sharing class CustomerOnboardingController {

    public class SearchResult {
        @AuraEnabled public Id accountId;
        @AuraEnabled public String name;
        @AuraEnabled public String gstin;
        @AuraEnabled public String pan;
        @AuraEnabled public String billingCity;
    }

    public class OnboardRequest {
        @AuraEnabled public Account acc;
        @AuraEnabled public Contact con;
    }

    /**
     * Search Account by exact GSTIN
     * @param gstin String GSTIN (expected uppercase 15 chars)
     * @return List<SearchResult> (0 or 1 record expected)
     */
    @AuraEnabled(cacheable=true)
    public static List<SearchResult> searchAccount(String gstin) {
        List<SearchResult> results = new List<SearchResult>();
        if (String.isBlank(gstin)) {
            return results;
        }
        String cleaned = gstin.trim();
        // Query with USER_MODE to respect FLS and sharing; use selective WHERE on GSTIN__c
        List<Account> accts = [
            SELECT Id, Name, GSTIN__c, PAN__c, BillingCity
            FROM Account
            WHERE GSTIN__c = :cleaned
            WITH USER_MODE
            LIMIT 5
        ];
        for (Account a : accts) {
            SearchResult s = new SearchResult();
            s.accountId = a.Id;
            s.name = a.Name;
            s.gstin = a.GSTIN__c;
            s.pan = a.PAN__c;
            s.billingCity = a.BillingCity;
            results.add(s);
        }
        return results;
    }

    /**
     * Onboard Customer by creating Account and Contact
     * @param request OnboardRequest containing acc (Account) and con (Contact)
     * @return Id of created Account
     */
    @AuraEnabled
    public static Id onboardCustomer(OnboardRequest request) {
        // Return early if inputs invalid
        if (request == null) {
            throw new AuraHandledException('Account data is required.');
        }
        if (request.acc == null) {
            throw new AuraHandledException('Account data is required.');
        }
        if (request.con == null) {
            throw new AuraHandledException('Contact data is required.');
        }
        
        Account acc = request.acc;
        Contact con = request.con;

        try {
            // Insert Account in USER_MODE
            Database.SaveResult accSr = Database.insert(acc, AccessLevel.USER_MODE);
            if (!accSr.isSuccess()) {
                String msg = accSr.getErrors() != null && accSr.getErrors().size() > 0 ? accSr.getErrors()[0].getMessage() : 'Unknown error creating Account';
                throw new AuraHandledException('Account creation failed: ' + msg);
            }
            Id newAccId = accSr.getId();

            // Set foreign key and insert Contact in USER_MODE
            con.AccountId = newAccId;
            Database.SaveResult conSr = Database.insert(con, AccessLevel.USER_MODE);
            if (!conSr.isSuccess()) {
                String msg2 = conSr.getErrors() != null && conSr.getErrors().size() > 0 ? conSr.getErrors()[0].getMessage() : 'Unknown error creating Contact';
                throw new AuraHandledException('Contact creation failed: ' + msg2);
            }
            return newAccId;
        } catch (AuraHandledException ahe) {
            throw ahe;
        } catch (Exception e) {
            // Surface controlled error to LWC
            throw new AuraHandledException('Onboarding failed: ' + e.getMessage());
        }
    }

}
