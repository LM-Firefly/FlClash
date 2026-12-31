use std::io;
use std::sync::Arc;

use concord_message::MessageChannel;
use concord_proto::ApiError;
use futures_util::future::{ready, BoxFuture, FutureExt};
use tokio::sync::{mpsc, watch};

use super::control::{Done, Endpoint, Starts};
#[cfg(not(target_os = "android"))]
use super::dial::dial_each;
use super::ground::Service;
use super::sources::Sources;
use crate::recipe::HostKind;
use crate::relay::{CorePort, Relay};
use crate::run::applying::{gone, Run};
use crate::run::collector::{Collector, Pace};
use crate::run::status::{CoreState, Log, Status};
use crate::run::{answer, is_session_ended, session_ended, Inputs, Reply};
use crate::topics::Topics;
use crate::usage::import_kept;
use crate::worker::Work;
use crate::{Device, Host};

/// Runs a Core that comes and goes without being asked, inside the app or in a
/// service of the system's.
pub(crate) struct Served {
    run: Arc<Run<Sources>>,
    asks: mpsc::UnboundedSender<Ask>,
    work: Work,
    dialing: Option<Dialing>,
    /// None where the extension takes what its Core counted, and keeps it in files.
    _collecting: Option<Work>,
    collector: Collector,
}

enum Ask {
    Open(Option<Reply>),
    /// Once the Core has been asked to run what it is started with.
    Started(BoxFuture<'static, Result<(), ApiError>>),
}

pub(super) struct Dialing {
    endpoint: watch::Sender<Option<Endpoint>>,
    work: Work,
}

impl Served {
    pub(super) fn start_worker(
        sources: Arc<Sources>,
        topics: Arc<Topics>,
        service: Arc<Service>,
        log: Log,
        dialing: Option<Dialing>,
    ) -> Self {
        let relay = sources.relay.clone();
        let screen = service.screen.subscribe();
        let run = Arc::new(Run::start_worker(
            sources.clone(),
            service.clone(),
            service,
            relay,
            topics,
            log,
        ));
        let (asks, asked) = mpsc::unbounded_channel();
        let work = open_each(run.clone(), sources.relay.sessions(), asked);
        let shown = run.shown().clone();
        let (collector, asked) = Collector::open(Pace {
            ready: shown.ready(),
            screen,
            core_stays: true,
        });
        let collecting = (sources.host.kind() == HostKind::Android).then(|| {
            Work::start(async move {
                import_kept(&sources.usage, &*sources.log).await;
                asked
                    .work(sources.clone(), sources.relay.clone(), shown)
                    .await;
            })
        });
        Served {
            run,
            collector,
            _collecting: collecting,
            asks,
            work: Work::start(work),
            dialing,
        }
    }

    fn starts_run(&self) -> Result<(), ApiError> {
        match self.run.inputs().starts_run() {
            true => Ok(()),
            false => Err(refused()),
        }
    }
}

pub struct CoreHere {
    pub(super) port: CorePort,
    hello: String,
    init: Option<String>,
}

impl CoreHere {
    pub async fn serve(
        &mut self,
        channel: impl MessageChannel,
        attached: impl FnOnce(),
    ) -> io::Result<()> {
        let init = self.init.as_deref();
        self.port.serve(channel, &self.hello, init, attached).await
    }
}

impl Host {
    /// `port` is for the Core that routes the traffic, which may be another one.
    pub fn serve_core(
        &self,
        device: Device,
        port: CorePort,
        log: impl Fn(&str) + Clone + Send + Sync + 'static,
    ) -> CoreHere {
        let hello = self.core_hello(device.debug);
        #[cfg(not(target_os = "android"))]
        if HostKind::of(&device.os) == HostKind::Tunnel {
            let (reader, here) = Relay::open();
            let (endpoint, reached) = watch::channel(None);
            let mut readers = reader.sessions();
            let dialing = dial_each(reached, port, hello.clone(), log.clone());
            let work = Work::start(async move {
                // Once reached it is given a config, which the Core in the app makes.
                if readers.wait_for(|sessions| *sessions > 0).await.is_ok() {
                    dialing.await;
                }
            });
            self.serve_with(device, log, Some((reader, Dialing { endpoint, work })));
            let init = self.engine.get().map(|engine| engine.sources.init_params());
            return CoreHere {
                port: here,
                hello,
                init,
            };
        }
        self.serve_with(device, log, None);
        CoreHere {
            port,
            hello,
            init: None,
        }
    }

    /// `apart` is for a Core in another process: the one inside the app, and what
    /// reaches the other.
    fn serve_with(
        &self,
        device: Device,
        log: impl Fn(&str) + Clone + Send + Sync + 'static,
        apart: Option<(Relay, Dialing)>,
    ) {
        let (reader, dialing) = apart.unzip();
        self.run_with(
            device,
            reader,
            Box::new(log.clone()),
            |sources, topics, service| {
                let served = Served::start_worker(sources, topics, service, Box::new(log), dialing);
                Box::new(served)
            },
        );
    }
}

fn refused() -> ApiError {
    ApiError::unsupported_capability("start", "the system starts and stops this one")
}

fn is_open(run: &Run<Sources>) -> bool {
    let status = run.shown().status();
    let core = run.caller();
    status.core == CoreState::Connected && core.is_some_and(|core| core.session() == status.session)
}

/// None before the first is asked for. One that could not be set up is tried
/// again when it is asked for once more.
async fn open_each(
    run: Arc<Run<Sources>>,
    mut sessions: watch::Receiver<u64>,
    mut asked: mpsc::UnboundedReceiver<Ask>,
) {
    let mut begun = false;
    let mut core = None;
    let lost = || {
        if run.caller().is_some() {
            return;
        }
        run.shown().edit(Status::core_unreached);
        if run.inputs().starts_run() {
            run.listening().lost();
        }
    };
    loop {
        let mut ask = tokio::select! {
            () = gone(core.as_ref()), if core.is_some() => {
                core = None;
                lost();
                continue;
            }
            Ok(()) = sessions.changed(), if begun => Ask::Open(None),
            Some(ask) = asked.recv() => ask,
            else => return,
        };
        begun = true;
        let opened = match run.caller() {
            None => Err(session_ended()),
            Some(_) if is_open(&run) => match &mut ask {
                Ask::Started(started) => started.await,
                Ask::Open(_) => Ok(()),
            },
            Some(core) => {
                run.shown().edit(Status::core_connects);
                run.open_or_tell(core).await
            }
        };
        let refused = opened.as_ref().err();
        let refused = refused.is_some_and(|error| !is_session_ended(error));
        if refused && run.inputs().starts_run() {
            run.listening().set(false);
        }
        if let Ask::Open(Some(reply)) = ask {
            let _ = reply.send(opened);
        }
        core = run.caller();
        // Before the first, one is on its way.
        if core.is_none() && *sessions.borrow() > 0 {
            lost();
        }
    }
}

impl Starts for Served {
    fn run(&self) -> &Run<Sources> {
        &self.run
    }

    fn abilities(&self) -> &'static [&'static str] {
        match self.run.inputs().starts_run() {
            true => &["start"],
            false => &[],
        }
    }

    fn connect(&self) {
        let _ = self.asks.send(Ask::Open(None));
    }

    fn start(&self) -> Result<(), ApiError> {
        self.starts_run()?;
        let _ = self.asks.send(Ask::Started(self.run.listen().boxed()));
        Ok(())
    }

    fn stop(&self) -> Result<(), ApiError> {
        self.starts_run()?;
        self.run.listening().set(false);
        Ok(())
    }

    fn restart(&self) -> Done {
        ready(Err(refused())).boxed()
    }

    /// A Core that was not open is given the whole config as it is opened.
    fn apply(&self, force: bool) -> Done {
        let applied = self.run.apply(force);
        let (reply, opened) = answer();
        let _ = self.asks.send(Ask::Open(Some(reply)));
        let done = async {
            match applied.await {
                Err(error) if is_session_ended(&error) => opened.await,
                applied => applied,
            }
        };
        done.boxed()
    }

    fn switched(&self) {
        self.run.switched();
        self.connect();
    }

    fn collect_usage(&self) {
        self.collector.take();
    }

    fn record_usage(&self, on: bool) {
        self.collector.record(on);
    }

    fn reach(&self, endpoint: Option<Endpoint>) {
        if let Some(dialing) = &self.dialing {
            dialing.endpoint.send_replace(endpoint);
        }
    }

    fn end(&self) -> Done {
        let dialing = self.dialing.as_ref().map(|dialing| dialing.work.end());
        let last = self.collector.last();
        let (opening, run) = (self.work.end(), self.run.end());
        let inputs = self.run.inputs();
        let relays = [Some(inputs.relay.clone()), inputs.reader.clone()];
        let ended = async move {
            opening.await;
            run.await;
            last.await;
            if let Some(dialing) = dialing {
                dialing.await;
            }
            relays.iter().flatten().for_each(Relay::end);
            Ok(())
        };
        ended.boxed()
    }
}
