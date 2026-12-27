/**
 * @description Test class for Context Handling Flows
 * Tests the flows that load a contact's name and create a case for them
 */
@IsTest
private class ContextHandlingFlowTest {
    @TestSetup
    static void setup() {
        insert new Contact(FirstName = 'Test', LastName = 'User');
    }

    @IsTest
    static void testLoadContactProfile() {
        // Set input variables for the flow
        Contact testContact = [SELECT Id FROM Contact LIMIT 1];
        Map<String, Object> inputs = new Map<String, Object>();
        inputs.put('contact_id', testContact.Id);

        // Run the flow
        Test.startTest();
        Flow.Interview.LoadContactProfile flowInterview = new Flow.Interview.LoadContactProfile(
            inputs
        );
        flowInterview.start();
        Test.stopTest();

        // Verify the expected outcome
        Assert.areEqual(
            'Test User',
            (String) flowInterview.getVariableValue('name'),
            'Full name should be returned'
        );
    }

    @IsTest
    static void testLoadContactProfileNotFound() {
        // Use the ID of a contact that no longer exists
        Contact testContact = [SELECT Id FROM Contact LIMIT 1];
        delete testContact;
        Map<String, Object> inputs = new Map<String, Object>();
        inputs.put('contact_id', testContact.Id);

        // Run the flow
        Test.startTest();
        Flow.Interview.LoadContactProfile flowInterview = new Flow.Interview.LoadContactProfile(
            inputs
        );
        flowInterview.start();
        Test.stopTest();

        // Verify no name is returned, so the agent treats the customer as unknown
        Assert.isTrue(
            String.isBlank((String) flowInterview.getVariableValue('name')),
            'No name should be returned'
        );
    }

    @IsTest
    static void testCreateContactCase() {
        // Set input variables for the flow
        Contact testContact = [SELECT Id FROM Contact LIMIT 1];
        Map<String, Object> inputs = new Map<String, Object>();
        inputs.put('contact_id', testContact.Id);
        inputs.put('session_id', 'SESSION-12345');
        inputs.put('subject', 'Router keeps restarting');
        inputs.put('details', 'It restarts every hour.');

        // Run the flow
        Test.startTest();
        Flow.Interview.CreateContactCase flowInterview = new Flow.Interview.CreateContactCase(
            inputs
        );
        flowInterview.start();
        Test.stopTest();

        // Verify the case belongs to the contact and mentions the session
        List<Case> cases = [
            SELECT CaseNumber, ContactId, Subject, Description
            FROM Case
        ];
        Assert.areEqual(1, cases.size(), 'One case should be created');
        Assert.areEqual(
            testContact.Id,
            cases[0].ContactId,
            'Case should belong to the contact'
        );
        Assert.areEqual(
            'Router keeps restarting',
            cases[0].Subject,
            'Subject should match'
        );
        Assert.isTrue(
            cases[0].Description.contains('It restarts every hour.') &&
            cases[0].Description.contains('SESSION-12345'),
            'Description should contain the details and the session ID'
        );
        Assert.areEqual(
            cases[0].CaseNumber,
            (String) flowInterview.getVariableValue('case_number'),
            'Case number should be returned'
        );
    }
}
