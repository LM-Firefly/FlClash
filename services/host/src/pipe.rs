use std::io;

use concord_message::{Incoming, MessageChannel, MessageReader, MessageWriter, SendError};
use tokio::sync::mpsc;

/// A connection whose far end is in this process.
pub struct Pipe {
    incoming: Receiver,
    deliver: Deliver,
}

pub struct Sender(mpsc::UnboundedSender<Vec<u8>>);
pub struct Receiver(mpsc::UnboundedReceiver<Vec<u8>>);
pub struct Deliver(Box<dyn FnMut(Vec<u8>) -> bool + Send>);

/// `deliver` answers false once nobody is there to take a message.
pub fn pipe(deliver: impl FnMut(Vec<u8>) -> bool + Send + 'static) -> (Sender, Pipe) {
    let (sender, incoming) = mpsc::unbounded_channel();
    let pipe = Pipe {
        incoming: Receiver(incoming),
        deliver: Deliver(Box::new(deliver)),
    };
    (Sender(sender), pipe)
}

impl Sender {
    pub fn send(&self, message: Vec<u8>) -> bool {
        self.0.send(message).is_ok()
    }
}

impl MessageChannel for Pipe {
    type Reader = Receiver;
    type Writer = Deliver;

    fn split(self) -> (Receiver, Deliver) {
        (self.incoming, self.deliver)
    }
}

impl MessageReader for Receiver {
    async fn recv(&mut self) -> io::Result<Option<Incoming>> {
        Ok(self.0.recv().await.map(Incoming::Message))
    }
}

impl MessageWriter for Deliver {
    async fn send(&mut self, message: Vec<u8>) -> Result<(), SendError> {
        if (self.0)(message) {
            return Ok(());
        }
        Err(SendError::Broken(io::ErrorKind::BrokenPipe.into()))
    }
}
