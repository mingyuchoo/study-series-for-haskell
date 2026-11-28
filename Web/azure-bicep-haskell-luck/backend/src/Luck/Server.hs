module Luck.Server
  ( server
  ) where

import Luck.Api (API, ProtectedAPI, PublicAPI)
import Luck.App (AppM)
import Luck.Handler.Admin (createItemH, deleteItemH, listItemsH, setActiveH, updateItemH)
import Luck.Handler.Auth (loginH, logoutH, signupRequestH, signupVerifyH)
import Luck.Handler.Catalog (catalogH)
import Luck.Handler.Profile (meH, updateMeH)
import Luck.Handler.Record (putRecordH, recordH, recordsH)
import Luck.Types.Auth (AuthUser)
import Luck.Web.Error (jsonErr)
import Servant
import Servant.Auth.Server (AuthResult (..), throwAll)

server :: ServerT API AppM
server = publicServer :<|> protectedServer

publicServer :: ServerT PublicAPI AppM
publicServer = signupRequestH :<|> signupVerifyH :<|> loginH :<|> logoutH :<|> catalogH

protectedServer :: AuthResult AuthUser -> ServerT ProtectedAPI AppM
protectedServer (Authenticated u) =
  meH u
    :<|> updateMeH u
    :<|> recordsH u
    :<|> recordH u
    :<|> putRecordH u
    :<|> listItemsH u
    :<|> createItemH u
    :<|> updateItemH u
    :<|> setActiveH u
    :<|> deleteItemH u
protectedServer _ = throwAll (jsonErr err401 "인증이 필요합니다.")
