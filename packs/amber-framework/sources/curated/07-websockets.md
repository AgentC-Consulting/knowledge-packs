# WebSockets and channels

In Amber's WebSocket support, all messages are routed through channels, and channel topics are where clients subscribe to listen for new messages. A channel class inherits from `Amber::Websockets::Channel` and can be generated with `amber g channel ChatRoom`.

## Channel callbacks

Channels define three public methods:

* `handle_joined` — called when a user joins a channel. Authorization logic can run here; for example, comparing `client_socket.session[:user_id]` against the message payload and calling `client_socket.disconnect!` on mismatch. This method is optional.
* `handle_message` — called when a user sends a message to a channel. This method is required. A common handler simply rebroadcasts the message to the other subscribers with the `rebroadcast!` method. Before the message is broadcast is the place to insert records into a database to keep message history.
* `handle_leave` — called when a user leaves the channel; when the socket connection breaks, this optional callback runs so a departure notice can be sent to connected clients.

## Example

```crystal
class ChatRoomChannel < Amber::Websockets::Channel
  def handle_joined(client_socket, message)
    # channel join functionality (authorization can happen here)
  end

  def handle_message(client_socket, msg)
    rebroadcast!(msg)
  end

  def handle_leave(client_socket)
    # channel leave functionality
  end
end
```

On the browser side, a client establishes the connection with `new Amber.Socket` in JavaScript, pushes messages through the `channel.push` function, and receives rebroadcast messages through a `channel.on('message_new')` listener.
