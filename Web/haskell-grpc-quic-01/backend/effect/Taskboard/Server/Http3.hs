-- | HTTP/3 어댑터: QUIC(UDP) 위에서 네이티브 gRPC, gRPC-Web, 정적 파일을 모두 처리합니다.
module Taskboard.Server.Http3 (start, Running (..)) where

import Control.Concurrent (forkIO)
import Control.Concurrent.Async (Async, async, waitEitherCatch)
import Control.Concurrent.Async qualified as Async
import Control.Concurrent.STM
import Control.Exception (finally, throwIO)
import Control.Monad (forever, join, void)
import Data.Text (Text)
import Network.HTTP2.Server.Internal (ServerIO (..))
import Network.HTTP3.Server qualified as H3
import Network.QUIC qualified as Quic
import Network.QUIC.Internal qualified as Quic
import Network.QUIC.Server qualified as Quic
import Network.TLS qualified as Tls
import Taskboard.Interface.Identity (commonName)
import Taskboard.Server.Config (Address (..), addressText)
import Taskboard.Server.Handler
import Taskboard.Server.Log (Level (..), shown)
import Taskboard.Server.Reply (toResponse)
import Taskboard.Server.Site (Site (..))
import Taskboard.Server.Tls

data Running = Running
    { thread :: Async ()
    , stop :: IO ()
    }

-- | UDP 소켓이 열린 뒤에 돌아옵니다.
start :: Site -> TlsMaterial -> Address -> IO Running
start site material address = do
    ready <- newEmptyTMVarIO
    stopper <- newTVarIO (pure ())
    thread <- async (Quic.run (config ready stopper) (serveConnection site))
    opened <- async (atomically (takeTMVar ready))
    waitEitherCatch thread opened >>= \case
        Right _ -> pure ()
        Left (Left problem) -> throwIO (userError (addressText address <> "/udp 를 열 수 없습니다: " <> show problem))
        Left (Right ()) -> throwIO (userError (addressText address <> "/udp 서버가 바로 끝났습니다"))
    pure
        Running
            { thread
            , stop = do
                join (readTVarIO stopper)
                void (Async.waitCatch thread)
            }
  where
    config ready stopper =
        Quic.defaultServerConfig
            { Quic.scAddresses = [(address.ip, address.port)]
            , Quic.scALPN = Just (\_ offered -> pure (if "h3" `elem` offered then "h3" else ""))
            , Quic.scCredentials = Tls.Credentials [material.credential]
            , -- 브라우저는 QUIC에서 클라이언트 인증서를 내지 못하므로 선택 사항입니다.
              Quic.scWantClientCert = True
            , Quic.scTlsHooks = serverHooks Optional material
            , Quic.scHooks = Quic.defaultHooks{Quic.onServerReady = atomically (putTMVar ready ())}
            , Quic.scInstallShutdownHandler = atomically . writeTVar stopper
            , Quic.scShutdownGrace = 0
            , Quic.scCloseReason = (Quic.ApplicationProtocolError 0x100, "server shutdown") -- H3_NO_ERROR
            }

serveConnection :: Site -> Quic.Connection -> IO ()
serveConnection site connection = do
    info <- Quic.getConnectionInfo connection
    if Quic.alpn info /= Just "h3"
        then site.logger Debug "h3가 아닌 QUIC 연결을 닫습니다"
        else do
            certificate <- (>>= commonName) <$> Quic.clientCertificateChain connection
            closed <- newTVarIO False
            result <-
                syncOnly $
                    H3.runIO connection H3.defaultConfig (pure . acceptRequests site connection certificate closed)
                        `finally` atomically (writeTVar closed True)
            case result of
                Right () -> pure ()
                Left problem -> site.logger Debug ("QUIC 연결 종료: " <> shown problem)

{-| 요청마다 스레드 하나. 클라이언트가 응답을 취소하거나(STOP_SENDING) 연결이 끝나면
@gone@이 성공하므로, 조용한 Watch도 곧바로 정리됩니다.
-}
acceptRequests :: Site -> Quic.Connection -> Maybe Text -> TVar Bool -> ServerIO Quic.Stream -> IO ()
acceptRequests site connection certificate closed io = forever $ do
    (stream, request) <- io.sioReadRequest
    let gone = Quic.isTxStreamResetSTM stream `orElse'` readTVar closed
    void . forkIO $ do
        -- 응답을 만드는 동안 조용한 연결이 유휴 시간 초과로 끊기지 않게 합니다.
        result <- syncOnly . Quic.keepAlive connection $ do
            reply <- handle site Quic certificate request
            response <- toResponse (gone >>= check) reply
            io.sioWriteResponse stream response
        case result of
            Right () -> pure ()
            Left problem -> site.logger Debug ("HTTP/3 요청 중단: " <> shown problem)
  where
    orElse' = liftA2 (||)
