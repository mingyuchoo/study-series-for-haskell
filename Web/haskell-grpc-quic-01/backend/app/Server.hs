module Main (main) where

import Control.Concurrent (forkIO)
import Control.Concurrent.MVar (newEmptyMVar, putMVar, takeMVar, tryPutMVar)
import Control.Monad (void)
import Data.Text qualified as T
import System.Environment (getEnvironment)
import System.Exit (die, exitFailure)
import System.Posix.Signals (Handler (Catch), installHandler, sigINT, sigTERM)
import Taskboard.Server (RunningServer (..), withServer)
import Taskboard.Server.Config (Config (..), parseConfig)
import Taskboard.Server.Log (Level (..), newLogger, shown)

main :: IO ()
main = do
    environment <- getEnvironment
    config <- either die pure (parseConfig (`lookup` environment))
    logger <- newLogger config.logLevel
    stopped <- newEmptyMVar
    let onSignal signal = installHandler signal (Catch (void (tryPutMVar stopped Nothing))) Nothing
    mapM_ onSignal [sigINT, sigTERM]
    outcome <- withServer logger config $ \server -> do
        let ui = shown server.httpsPort
        logger Info ("웹 UI와 gRPC-Web  https://localhost:" <> ui <> " (HTTP/3 우선, HTTP/2 대체)")
        logger Info ("mTLS 로그인       https://localhost:" <> shown server.mtlsPort <> "/login (HTTP/2, 클라이언트 인증서 필수)")
        logger Info ("네이티브 gRPC     https://localhost:" <> ui <> " (HTTP/3), https://localhost:" <> shown server.grpcPort <> " (HTTP/2)")
        void (forkIO (server.wait >>= putMVar stopped . Just))
        takeMVar stopped
    case outcome of
        Nothing -> logger Info "서버를 종료했습니다"
        Just reason -> logger Error (T.unwords ["리스너가 멈췄습니다:", reason]) >> exitFailure
