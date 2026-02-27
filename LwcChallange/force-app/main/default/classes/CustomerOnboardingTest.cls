@IsTest
private class CustomerOnboardingTest {

    @TestSetup
    static void makeData() {
        // Mock outbound HTTP callouts that may be invoked by org triggers/classes on Account/Contact DML
        Test.setMock(HttpCalloutMock.class, new Generic200JsonMock());
        
        // Existing Account with a GSTIN to hit positive search
        Account a = new Account(
            Name = 'Existing Customer',
            GSTIN__c = '27ABCDE1234F1Z5',
            PAN__c = 'ABCDE1234F',
            BillingCity = 'Pune',
            Industry = 'Banking'
        );
        insert a;
    }

    @IsTest
    static void testSearchAccount_Found() {
        Test.startTest();
        List<CustomerOnboardingController.SearchResult> results =
            CustomerOnboardingController.searchAccount('27ABCDE1234F1Z5');
        Test.stopTest();

        System.assertNotEquals(0, results.size(), 'Expected at least one result');
        CustomerOnboardingController.SearchResult sr = results[0];
        System.assertNotEquals(null, sr.accountId, 'Account id should be present');
        System.assertEquals('27ABCDE1234F1Z5', sr.gstin, 'GSTIN should match');
        System.assertEquals('ABCDE1234F', sr.pan, 'PAN should match');
        System.assertEquals('Pune', sr.billingCity, 'City should match');
    }

    @IsTest
    static void testSearchAccount_NotFound() {
        Test.startTest();
        List<CustomerOnboardingController.SearchResult> results =
            CustomerOnboardingController.searchAccount('29ZZZZZ9999Z9Z9');
        Test.stopTest();

        System.assertEquals(0, results.size(), 'Expected 0 results for unknown GSTIN');
    }

    @IsTest
    static void testOnboardCustomer_CreatesAccountAndContact() {
        // Mock outbound HTTP callouts that may be invoked by org triggers/classes on Account/Contact DML
        // MUST be set before Test.startTest()
        Test.setMock(HttpCalloutMock.class, new Generic200JsonMock());
        
        // Prepare Account + Contact
        Account acc = new Account(
            Name = 'NewBiz Pvt Ltd',
            GSTIN__c = '08PQRSX6789K1Z2',
            PAN__c = 'PQRSX6789K',
            BillingCity = 'Jaipur',
            Industry = 'Apparel'
        );
        Contact con = new Contact(
            LastName = 'Doe',
            Email = 'john.doe@example.com',
            Phone = '9999999999',
            Title = 'Manager'
        );

        // Create wrapper request
        CustomerOnboardingController.OnboardRequest request = 
            new CustomerOnboardingController.OnboardRequest();
        request.acc = acc;
        request.con = con;

        Id createdAccId;
        Test.startTest();
        createdAccId = CustomerOnboardingController.onboardCustomer(request);
        Test.stopTest();

        System.assertNotEquals(null, createdAccId, 'Should return created Account Id');

        Account created = [SELECT Id, Name, GSTIN__c, PAN__c, BillingCity FROM Account WHERE Id = :createdAccId LIMIT 1];
        System.assertEquals('NewBiz Pvt Ltd', created.Name, 'Account name should match');
        System.assertEquals('08PQRSX6789K1Z2', created.GSTIN__c, 'GSTIN should match');
        System.assertEquals('PQRSX6789K', created.PAN__c, 'PAN should match');

        Contact createdCon = [SELECT Id, AccountId, LastName, Email FROM Contact WHERE AccountId = :createdAccId LIMIT 1];
        System.assertEquals('Doe', createdCon.LastName, 'Contact LastName should match');
        System.assertEquals(createdAccId, createdCon.AccountId, 'Contact should be linked to Account');
    }

    @IsTest
    static void testOnboardCustomer_ValidationErrors() {
        Test.startTest();
        // Null request
        Boolean exceptionThrown = false;
        try {
            CustomerOnboardingController.onboardCustomer(null);
        } catch (AuraHandledException e) {
            exceptionThrown = true;
            System.assertNotEquals(null, e, 'Exception should not be null');
        } catch (Exception e) {
            System.assert(false, 'Expected AuraHandledException but got: ' + e.getTypeName());
        }
        System.assert(exceptionThrown, 'Expected AuraHandledException for null request');
        
        // Null account in request
        exceptionThrown = false;
        try {
            CustomerOnboardingController.OnboardRequest request = 
                new CustomerOnboardingController.OnboardRequest();
            request.acc = null;
            request.con = new Contact(LastName = 'X');
            CustomerOnboardingController.onboardCustomer(request);
        } catch (AuraHandledException e) {
            exceptionThrown = true;
            System.assertNotEquals(null, e, 'Exception should not be null');
        } catch (Exception e) {
            System.assert(false, 'Expected AuraHandledException but got: ' + e.getTypeName());
        }
        System.assert(exceptionThrown, 'Expected AuraHandledException for null Account');
        
        // Null contact in request
        exceptionThrown = false;
        try {
            CustomerOnboardingController.OnboardRequest request = 
                new CustomerOnboardingController.OnboardRequest();
            request.acc = new Account(Name = 'X');
            request.con = null;
            CustomerOnboardingController.onboardCustomer(request);
        } catch (AuraHandledException e) {
            exceptionThrown = true;
            System.assertNotEquals(null, e, 'Exception should not be null');
        } catch (Exception e) {
            System.assert(false, 'Expected AuraHandledException but got: ' + e.getTypeName());
        }
        System.assert(exceptionThrown, 'Expected AuraHandledException for null Contact');
        
        Test.stopTest();
    }

    // Generic callout mock for org-level Http.send() invoked by triggers/classes
    private class Generic200JsonMock implements HttpCalloutMock {
        public HTTPResponse respond(HTTPRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setStatus('OK');
            res.setBody('{"success": true}');
            res.setHeader('Content-Type', 'application/json');
            return res;
        }
    }
}
