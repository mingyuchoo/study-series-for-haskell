module Adapters.Security.UuidTokenIssuer
  ( uuidTokenIssuer
  ) where

import Application.Identity.Roles (TokenIssuer (..))

import Data.UUID qualified as UUID
import Data.UUID.V4 qualified as UUIDv4

uuidTokenIssuer :: TokenIssuer
uuidTokenIssuer = TokenIssuer {issueToken = UUID.toText <$> UUIDv4.nextRandom}
