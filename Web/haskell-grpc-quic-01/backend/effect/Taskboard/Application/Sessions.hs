-- | 인증서를 낼 수 없는 연결(브라우저의 HTTP/3)을 위한 로그인.
module Taskboard.Application.Sessions (Sessions (..), signIn, findActive, signOut) where

import Data.Text (Text)
import Taskboard.Application.Ports
import Taskboard.Domain

data Sessions = Sessions
    { repository :: SessionRepository
    , nextToken :: TokenGenerator
    , clock :: Clock
    }

-- | 호출하기 전에 이름이 mTLS로 확인되어 있어야 합니다.
signIn :: Sessions -> Text -> IO SessionToken
signIn sessions name = do
    now <- sessions.clock
    token <- sessions.nextToken
    sessions.repository.deleteExpired now
    sessions.repository.insert (sessionId token) (openSession name now)
    pure token

findActive :: Sessions -> SessionId -> IO (Maybe Session)
findActive sessions key = do
    now <- sessions.clock
    found <- sessions.repository.find key
    pure $ case found of
        Just session | isActive session now -> Just session
        _ -> Nothing

-- | 같은 사용자의 모든 세션을 끝냅니다. 훔친 쿠키가 있었다면 함께 무효가 됩니다.
signOut :: Sessions -> Text -> IO ()
signOut sessions = sessions.repository.deleteAllOf
