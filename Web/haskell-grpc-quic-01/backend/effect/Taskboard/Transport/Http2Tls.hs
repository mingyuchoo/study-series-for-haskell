-- | TLS 연결 위에서 http2 라이브러리를 돌리기 위한 다리. 서버와 클라이언트가 함께 씁니다.
module Taskboard.Transport.Http2Tls (withHttp2Config) where

import Control.Exception (bracket)
import Data.ByteString.Lazy qualified as BL
import Foreign.Marshal.Alloc (free, mallocBytes)
import Network.HTTP2.Server qualified as H2
import Network.Socket (Socket, getPeerName, getSocketName)
import Network.Socket.BufferPool (makeRecvN)
import Network.TLS qualified as Tls

withHttp2Config :: Tls.Context -> Socket -> (H2.Config -> IO a) -> IO a
withHttp2Config context socket body = bracket (mallocBytes bufferSize) free $ \buffer -> do
    readN <- makeRecvN "" (Tls.recvData context)
    mine <- getSocketName socket
    peer <- getPeerName socket
    body
        H2.defaultConfig
            { H2.confWriteBuffer = buffer
            , H2.confBufferSize = bufferSize
            , H2.confSendAll = Tls.sendData context . BL.fromStrict
            , H2.confReadN = readN
            , H2.confMySockAddr = mine
            , H2.confPeerSockAddr = peer
            }
  where
    bufferSize = 16384
