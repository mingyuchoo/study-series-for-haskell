{-| 전송과 무관한 응답. http2와 http3는 같은 http-semantics 타입을 쓰므로 변환도
하나면 됩니다.
-}
module Taskboard.Server.Reply (Reply (..), Body (..), empty, toResponse) where

import Control.Concurrent.STM (STM)
import Data.ByteString (ByteString)
import Data.ByteString.Builder (byteString)
import Data.IORef (newIORef, readIORef, writeIORef)
import Network.HTTP.Semantics.Server qualified as H
import Network.HTTP.Types (Header, Status)

data Reply = Reply
    { status :: Status
    , headers :: [Header]
    , body :: Body
    }

data Body
    = NoBody
    | Full ByteString
    | {-| 조각을 보내는 함수와, 상대가 떠나면 성공하는 'STM'을 받습니다. 돌려준 헤더는
      HTTP 트레일러로 나갑니다.
      -}
      Streamed ((ByteString -> IO ()) -> STM () -> IO [Header])

empty :: Status -> Reply
empty status = Reply{status, headers = [], body = NoBody}

toResponse :: STM () -> Reply -> IO H.Response
toResponse gone reply = case reply.body of
    NoBody -> pure (H.responseNoBody reply.status reply.headers)
    Full bytes -> pure (H.responseBuilder reply.status reply.headers (byteString bytes))
    Streamed run -> do
        trailers <- newIORef []
        let stream write flush = run (\bytes -> write (byteString bytes) >> flush) gone >>= writeIORef trailers
            maker = \case
                Just _ -> pure (H.NextTrailersMaker maker)
                Nothing -> H.Trailers <$> readIORef trailers
        pure (H.setResponseTrailersMaker (H.responseStreaming reply.status reply.headers stream) maker)
