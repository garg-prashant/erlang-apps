# Narada

A real-time chat application built with **Erlang/OTP** and **Cowboy**, featuring a modern dark theme UI.

## Features

- **Real-time messaging** via WebSockets
- **User registration & login**
- **1-on-1 private chat**
- **Group chat** with multi-member support
- **Online/offline status** indicators
- **Typing indicators**
- **Read receipts**
- **Emoji picker**
- **Chat history** (in-memory with ETS)
- **Mobile responsive** design
- **Dark theme UI**

## Architecture

```
narada_app (OTP Application)
├── narada_sup (Supervisor)
│   ├── narada_user_server (GenServer - user management)
│   └── narada_chat_server (GenServer - chat & message management)
├── narada_ws_handler (Cowboy WebSocket handler)
├── narada_api_handler (REST API handler)
└── priv/static/index.html (Frontend SPA)
```

### Tech Stack

| Component | Technology |
|-----------|------------|
| Language | Erlang/OTP 24+ |
| HTTP Server | Cowboy 2.9 |
| JSON | jsx 3.1 |
| Build Tool | Rebar3 |
| Storage | ETS (in-memory) |
| Frontend | Vanilla HTML/CSS/JS |
| Protocol | WebSocket |

## Prerequisites

- Erlang/OTP 24 or later
- Rebar3

## Quick Start

```bash
# Clone the repo
git clone https://github.com/garg-prashant/erlang-apps.git
cd erlang-apps

# Fetch dependencies and compile
rebar3 compile

# Start the application
rebar3 shell
```

Open your browser at **http://localhost:8080**

## Usage

1. **Register** a new account with username and password
2. **Login** with your credentials
3. **Browse contacts** in the Contacts tab
4. **Click a contact** to open a chat
5. **Send messages** in real-time
6. **Create groups** using the group icon in the header
7. Open **multiple browser tabs** to simulate multiple users

## WebSocket API

All communication uses JSON over WebSocket at `/ws`.

### Register
```json
{"type": "register", "username": "alice", "password": "secret"}
```

### Login
```json
{"type": "login", "username": "alice", "password": "secret"}
```

### Send Message
```json
{"type": "message", "to": "bob", "content": "Hello!", "msg_type": "text"}
```

### Get Chat History
```json
{"type": "get_history", "partner": "bob"}
```

### Typing Indicator
```json
{"type": "typing", "to": "bob", "is_typing": true}
```

### Create Group
```json
{"type": "create_group", "name": "Team", "members": ["bob", "charlie"]}
```

### Send Group Message
```json
{"type": "group_message", "group_id": "<id>", "content": "Hello team!"}
```

## Project Structure

```
erlang-apps/
├── rebar.config              # Build configuration & dependencies
├── src/
│   ├── narada.app.src        # OTP application resource file
│   ├── narada_app.erl        # Application behaviour
│   ├── narada_sup.erl        # Supervisor
│   ├── narada_user_server.erl    # User management GenServer
│   ├── narada_chat_server.erl    # Chat & messaging GenServer
│   ├── narada_ws_handler.erl     # WebSocket handler
│   └── narada_api_handler.erl    # REST API handler
├── priv/
│   └── static/
│       └── index.html        # Frontend SPA
└── README.md
```

## License

Apache-2.0
