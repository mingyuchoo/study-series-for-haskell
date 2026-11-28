module Luck.Authz
    ( requireAdmin
    ) where

import           Control.Monad          (unless)
import           Control.Monad.Except   (throwError)
import           Luck.App               (AppM)
import           Luck.Error             (DomainError (..))
import           Luck.Handler.Util      (runDB)
import           Luck.Repository.User   (userIsAdmin)
import           Luck.Types.Auth        (AuthUser (..))
import           Luck.Web.Error         (toServerError)

requireAdmin :: AuthUser -> AppM ()
requireAdmin u = do
  ok <- runDB (\p -> userIsAdmin p (auId u))
  unless ok $ throwError (toServerError (Forbidden "관리자 권한이 필요합니다."))
