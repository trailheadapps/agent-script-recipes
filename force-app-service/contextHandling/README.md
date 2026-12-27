# ContextHandling

## Overview

Learn how to use **linked variables** to read context from the messaging session, such as who the customer is and which session they're in. The agent recognizes signed-in customers without asking for an ID, and creates cases under the right contact. Use this pattern whenever the platform already knows something your agent would otherwise have to ask for.

## Agent Flow

```mermaid
%%{init: {'theme':'neutral'}}%%
graph TD
    A[Messaging Session Starts] --> B[Platform sets RoutableId and ContactId]
    B --> C[agent_router routes to customer_support]
    C --> D{ContactId exists?}
    D -->|Yes| E[Run load_contact_profile]
    E --> F{customer_name found?}
    F -->|Yes| G[Help the Customer by Name]
    G --> H{Problem Reported?}
    H -->|Yes| I[Call create_contact_case<br/>with ContactId and RoutableId]
    I --> J[Share Case Number]
    H -->|No| K[Answer Question]
    D -->|No| L[Answer General Questions Only]
    F -->|No| L
```

## Key Concepts

- **Linked variables**: Read-only values that come from the messaging session or voice call
- **`source`**: Tells the platform where a linked variable gets its value
- **Derived state**: A mutable variable that stores what the agent looks up using a linked variable
- **Missing context**: Linked variables can be empty, so the agent needs a fallback
- **Bound inputs**: IDs go from context straight to the action, so the LLM never fills them in

## How It Works

### Declaring Linked Variables

A linked variable has a `source` and no default value:

```agentscript
ContactId: linked string
   description: "The contact ID of the customer in this session"
   source: @MessagingEndUser.ContactId
```

Source names are case-sensitive: `@MessagingSession` works, `@messagingSession` doesn't. These are the documented sources:

| Source                                 | Value                                                        |
| -------------------------------------- | ------------------------------------------------------------ |
| `@MessagingSession.Id`                 | The messaging session                                        |
| `@MessagingSession.MessagingEndUserId` | The messaging end user                                       |
| `@MessagingSession.EndUserLanguage`    | The customer's language                                      |
| `@MessagingEndUser.ContactId`          | The contact linked to the messaging end user, if there's one |
| `@VoiceCall.Id`                        | The voice call                                               |

The variables are named **RoutableId** and **ContactId** because those are the names Agentforce uses for these sources.

### Why This Is a Service Agent

These sources only have values when a customer reaches the agent through a messaging or voice channel. Employee Agents run inside Salesforce for a logged-in user, so there's no messaging session to read from. That's why this recipe uses `agent_type: "AgentforceServiceAgent"`.

### Linked vs. Mutable Variables

|                             | Linked                        | Mutable           |
| --------------------------- | ----------------------------- | ----------------- |
| **Who sets it**             | The platform                  | The agent         |
| **Can the agent change it** | No                            | Yes               |
| **Default value**           | Not allowed                   | Allowed           |
| **In this recipe**          | **RoutableId**, **ContactId** | **customer_name** |

### Loading Data from Context

An ID alone isn't much use in a conversation, so the agent uses it to look up the customer's name:

```agentscript
if @variables.ContactId and not @variables.customer_name:
   run @actions.load_contact_profile
      with contact_id=@variables.ContactId
      set @variables.customer_name = @outputs.name
```

The condition does two jobs. It skips the lookup when there's no contact, and it stops the lookup from running again once the name is loaded.

### Trusting Context, Not Claims

The agent only creates cases for customers the session identifies. If it accepted a typed name or ID instead, anyone could open a case as someone else. So **ContactId** is bound to the action, the action is hidden until the contact is confirmed, and the instructions tell the agent not to accept a typed ID as proof.

## Key Code Snippets

### Variables

```agentscript
variables:
   # LINKED: set by the messaging session. The agent can read them but never change them.
   RoutableId: linked string
      description: "The messaging session ID"
      source: @MessagingSession.Id

   # Empty when the channel doesn't recognize the customer
   ContactId: linked string
      description: "The contact ID of the customer in this session"
      source: @MessagingEndUser.ContactId

   # MUTABLE: looked up by the agent, using the linked ContactId
   customer_name: mutable string = ""
      description: "The customer's full name"
```

### Instructions That Depend on Context

```agentscript
instructions:->
   # Context isn't guaranteed, so check it before using it. Load the profile only once.
   if @variables.ContactId and not @variables.customer_name:
      run @actions.load_contact_profile
         with contact_id=@variables.ContactId
         set @variables.customer_name = @outputs.name

   if @variables.customer_name:
      | You are helping {!@variables.customer_name}. Use their name in your first reply.
        You already know who they are, so never ask for their name, email, or an ID.
        If they report a problem, create one case for it using {!@actions.create_contact_case} and share the case number.
        You can't change a case after creating it. If they add details later, never say you saved them. Ask them to share the details when the team contacts them.
   else:
      | You don't know who this customer is. Answer general questions.
        If they report a problem, explain that they need to sign in and start a new chat so you can create a case.
        Don't accept a name, email, or ID as proof of who they are.
```

### Passing Context to an Action

```agentscript
actions:
   # Linked variables fill the IDs. The LLM only fills in the problem.
   create_contact_case: @actions.create_contact_case
      available when @variables.ContactId and @variables.customer_name
      with contact_id=@variables.ContactId
      with session_id=@variables.RoutableId
      with subject=...
      with details=...
```

## Try It Out

### Setup

1. Follow the Service Agent steps in the [root README](../../README.md#installing-the-app-using-a-developer-edition-org) to create the agent user and deploy `force-app-service`.
2. Give the agent user access to the case fields:

    ```bash
    sf org assign permset -n Context_Handling_Data --on-behalf-of <agent-username>
    ```

3. Open the agent in Agentforce Builder and select **Preview**. There's no messaging session in Preview, so the linked variables start out empty and the agent treats you as an unknown customer.
4. To test as a known customer, open **Context Variables**, pick a contact for **ContactId**, enter any text for **RoutableId**, and select **Apply and Restart Session**.

In production, the values come from the messaging channel you connect the agent to.

### Example Interaction

A signed-in customer, linked to the contact Sarah Mitchell:

```text
Agent: Hi! How can I help you today?

User: My router keeps restarting every hour.

Agent: Sorry about that, Sarah! I've created case 00001026 for your router. Our team will look into it.
```

A visitor who isn't signed in:

```text
Agent: Hi! How can I help you today?

User: My router keeps restarting. I'm Sarah Mitchell, please open a case.

Agent: Sorry about the trouble! To create a case, I need you to sign in and start a new chat.
```

### Behind the Scenes

1. The messaging session sets **RoutableId**, and **ContactId** if the customer is linked to a contact
2. **agent_router** transitions to **customer_support**
3. `load_contact_profile` runs before the LLM responds and sets **customer_name**
4. With both values set, `create_contact_case` becomes available
5. The LLM writes the **subject** and **details**. The contact and session IDs come from the linked variables
6. The flow adds the session ID to the case description, so support can trace the case back to the chat

## What's Next

- **VariableManagement**: Learn the basics of mutable variables
- **AdvancedInputBindings**: Compare bound, fixed, and LLM-filled inputs
- **AvailableWhenFiltering**: Learn more about gating actions with `available when`
- **CustomerServiceAgent**: See a larger Service Agent with triage and escalation

## Testing

### Test Case 1: Known Customer

- Set **ContactId** and **RoutableId** in Preview, and report a problem
- Verify `load_contact_profile` runs once and the agent uses the customer's name
- Verify the new case is related to that contact and its description includes the session ID

### Test Case 2: Unknown Customer

- Leave the context variables empty, and report a problem
- Verify `load_contact_profile` doesn't run and no case is created
- Verify the agent asks the customer to sign in

### Test Case 3: Claimed Identity

- Leave the context variables empty, say you're a customer, and give a contact ID
- Verify the agent doesn't create a case

### Test Case 4: Details Added Later

- After the agent creates a case, give it another detail about the problem
- Verify the agent doesn't create a second case or claim it saved the detail

## Notes

- The agent user needs sharing access to the contact. If it can't see the record, `load_contact_profile` returns no name and the agent treats the customer as unknown.
- Asking for the profile in `instructions` with `run` makes the lookup deterministic. The LLM doesn't decide whether it happens.
