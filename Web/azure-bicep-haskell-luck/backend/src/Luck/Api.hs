module Luck.Api
  ( API
  , ProtectedAPI
  , PublicAPI
  , api
  ) where

import Data.Text (Text)
import Data.Time (Day)
import Luck.Types.Auth (AuthResp, AuthUser, LoginReq, SignupReq, VerifyReq)
import Luck.Types.Checklist
  ( AdminCatalogItem
  , CatalogItem
  , ChecklistActiveReq
  , ChecklistCreateReq
  , ChecklistUpdateReq
  )
import Luck.Types.Common (MessageResp)
import Luck.Types.Record (RecordDTO, RecordUpdate)
import Luck.Types.User (ProfileUpdate, UserDTO)
import Servant
import Servant.Auth.Server (Auth, JWT)

type PublicAPI =
  "auth" :> "signup" :> "request" :> ReqBody '[JSON] SignupReq :> Post '[JSON] MessageResp
    :<|> "auth" :> "signup" :> "verify" :> ReqBody '[JSON] VerifyReq :> Post '[JSON] AuthResp
    :<|> "auth" :> "login" :> ReqBody '[JSON] LoginReq :> Post '[JSON] AuthResp
    :<|> "auth" :> "logout" :> Post '[JSON] MessageResp
    :<|> "catalog" :> Get '[JSON] [CatalogItem]

type ProtectedAPI =
  "me" :> Get '[JSON] UserDTO
    :<|> "me" :> ReqBody '[JSON] ProfileUpdate :> Put '[JSON] UserDTO
    :<|> "records"
      :> QueryParam "from" Day
      :> QueryParam "to" Day
      :> Get '[JSON] [RecordDTO]
    :<|> "records" :> Capture "date" Day :> Get '[JSON] RecordDTO
    :<|> "records" :> Capture "date" Day :> ReqBody '[JSON] RecordUpdate :> Put '[JSON] RecordDTO
    :<|> "admin" :> "catalog" :> Get '[JSON] [AdminCatalogItem]
    :<|> "admin" :> "catalog" :> ReqBody '[JSON] ChecklistCreateReq :> Post '[JSON] AdminCatalogItem
    :<|> "admin" :> "catalog" :> Capture "key" Text :> ReqBody '[JSON] ChecklistUpdateReq :> Put '[JSON] AdminCatalogItem
    :<|> "admin" :> "catalog" :> Capture "key" Text :> "active" :> ReqBody '[JSON] ChecklistActiveReq :> Put '[JSON] AdminCatalogItem
    :<|> "admin" :> "catalog" :> Capture "key" Text :> Delete '[JSON] MessageResp

type API =
  "api"
    :> ( PublicAPI
           :<|> (Auth '[JWT] AuthUser :> ProtectedAPI)
       )

api :: Proxy API
api = Proxy
