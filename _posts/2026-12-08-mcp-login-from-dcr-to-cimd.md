---
layout: post
title: "MCP login: from Dynamic Client Registration to Client ID Metadata Documents"
date: 2026-12-08
tags: [mcp, oauth, claude-code, accounting]
description: The Moneybird MCP login no longer offered Dynamic Client Registration. What the client identity was before, what it is now, and how the login flows differ.
---

*If it takes 10 minutes to fix it, you should blog about it.*

## The problem

One morning my Claude Code session could not connect any more: `Couldn't reconnect to moneybird: CONNECTION_CLOSED`. My bookkeeping through MCP stopped.

It seemed that the `registration_endpoint` was removed from the OAuth metadata of [Moneybird](https://www.moneybird.com/) (`/.well-known/oauth-authorization-server`). The metadata now listed `client_id_metadata_document_supported: true`. That implied that Dynamic Client Registration (DCR) was no longer available, and that clients use Client ID Metadata Documents (CIMD) instead. So I had to move from DCR to CIMD.

## Before and after

The client identity answers the question "which application asks for access?". The login of the user did not change. Before, the client used Dynamic Client Registration (DCR, [RFC 7591](https://www.rfc-editor.org/rfc/rfc7591)). After, it uses a Client ID Metadata Document (CIMD, [IETF Internet-Draft](https://datatracker.ietf.org/doc/draft-ietf-oauth-client-id-metadata-document/)).

```
                    Before (DCR)                    After (CIMD)
                    ------------                    ------------
client_id           random string from Moneybird    HTTPS URL of the client maker
client_secret       yes, stored in ~/.mcp-auth      none
who creates it      Moneybird, at registration      the client maker, once, for all users
Moneybird stores    one client per installation     nothing; reads the document at login
first connection    register, then log in           log in directly
```

## The visuals

### Before: mcp-remote with DCR

![Sequence diagram before: mcp-remote gets the OAuth metadata, registers a new client and receives a client ID and secret, logs the user in through the browser, exchanges the code for tokens with the secret, and calls the MCP server with the access token.](/assets/images/mcp-login-from-dcr-to-cimd-before.svg)

### After: Claude Code with CIMD

![Sequence diagram after: Claude Code gets the OAuth metadata, sends a URL as client ID, Moneybird fetches the client document from that URL, the user logs in through the browser, Claude Code exchanges the code for tokens with PKCE and no secret, and calls the MCP server.](/assets/images/mcp-login-from-dcr-to-cimd-after.svg)

## References

  - [RFC 7591: OAuth 2.0 Dynamic Client Registration Protocol](https://www.rfc-editor.org/rfc/rfc7591). The "before" method.
  - [OAuth Client ID Metadata Document](https://datatracker.ietf.org/doc/draft-ietf-oauth-client-id-metadata-document/). The "after" method. This is an active IETF Internet-Draft, not an RFC yet (December 2026).
  - [MCP specification, Authorization (2025-11-25)](https://modelcontextprotocol.io/specification/2025-11-25/basic/authorization). How MCP clients and servers use client ID metadata documents, dynamic client registration and pre-registration.
  - [RFC 8414: OAuth 2.0 Authorization Server Metadata](https://www.rfc-editor.org/rfc/rfc8414). The `/.well-known/oauth-authorization-server` document.
  - [RFC 7636: Proof Key for Code Exchange (PKCE)](https://www.rfc-editor.org/rfc/rfc7636). How a client without a secret proves the login.
