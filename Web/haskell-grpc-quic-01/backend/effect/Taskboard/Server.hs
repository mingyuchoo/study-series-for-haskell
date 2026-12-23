-- | 조립 지점(composition root). 구현을 포트에 꽂고 리스너를 띄웁니다.
module Taskboard.Server (RunningServer (..), withServer) where

import Control.Concurrent.Async (Async, waitAnyCatch, withAsync)
import Control.Exception (bracket)
import Data.Text (Text)
import Data.Text qualified as T
import Network.Socket (PortNumber)
import Network.Socket qualified as Socket
import System.Directory (createDirectoryIfMissing)
import System.FilePath (takeDirectory)
import Taskboard.Application.Sessions (Sessions (..))
import Taskboard.Application.Tasks (Tasks (..))
import Taskboard.Infrastructure.EventBus (newBroadcastBus)
import Taskboard.Infrastructure.Sqlite (Store (..), withStore)
import Taskboard.Infrastructure.System
import Taskboard.Interface.Routing (altSvc)
import Taskboard.Server.Assets (loadAssets)
import Taskboard.Server.Config
import Taskboard.Server.Handler (Endpoint (..))
import Taskboard.Server.Http2 qualified as Http2
import Taskboard.Server.Http3 qualified as Http3
import Taskboard.Server.Log (Logger)
import Taskboard.Server.Service (Service (..))
import Taskboard.Server.Site (newSite)
import Taskboard.Server.Tls

data RunningServer = RunningServer
    { httpsPort :: PortNumber
    -- ^ TCP(HTTP/2)와 UDP(HTTP/3)가 같은 번호를 씁니다.
    , mtlsPort :: PortNumber
    , grpcPort :: PortNumber
    , wait :: IO Text
    -- ^ 리스너 중 하나라도 멈추면 이유를 돌려줍니다.
    }

-- | 주어진 동작이 끝나면 모든 리스너와 연결을 닫습니다.
withServer :: Logger -> Config -> (RunningServer -> IO a) -> IO a
withServer logger config body = do
    material <- loadTlsMaterial config
    assets <- loadAssets logger config.assetsDir
    createDirectoryIfMissing True (takeDirectory config.database)
    withStore config.database $ \store -> do
        -- 묶음 커밋은 초당 수천 건을 발행하므로, 구독자가 잠깐 늦어도 끊기지 않을 만큼 둡니다.
        bus <- newBroadcastBus 4096
        let tasks = Tasks{repository = store.tasks, events = bus, clock = systemClock, nextId = uuidGenerator}
            sessions = Sessions{repository = store.sessions, nextToken = randomTokens, clock = systemClock}
            service = Service{tasks, sessions, sessionCheckMicros = 2_000_000}
        listening config.httpsAddress $ \(public, httpsPort) ->
            listening config.mtlsAddress $ \(mtls, mtlsPort) ->
                listening config.grpcAddress $ \(grpc, grpcPort) -> do
                    let site = newSite service assets sessions logger config.publicHost httpsPort mtlsPort
                        advertised = if config.advertiseHttp3 then Just (altSvc (fromIntegral httpsPort)) else Nothing
                        quicAddress = Address{ip = config.httpsAddress.ip, port = httpsPort}
                    bracket (Http3.start site material quicAddress) (.stop) $ \quic ->
                        withAsync (Http2.serve site material Ignored (Public advertised) public) $ \a ->
                            withAsync (Http2.serve site material Required Mtls mtls) $ \b ->
                                withAsync (Http2.serve site material Required GrpcOnly grpc) $ \c ->
                                    body RunningServer{wait = waitAny [quic.thread, a, b, c], ..}
  where
    listening address = bracket (Http2.listen address) (Socket.close . fst)

waitAny :: [Async ()] -> IO Text
waitAny threads = do
    (_, result) <- waitAnyCatch threads
    pure (either (T.pack . show) (const "리스너가 끝났습니다") result)
