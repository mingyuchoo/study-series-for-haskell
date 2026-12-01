module Application.Contexts.SignIn
  ( run
  ) where

import Application.Roles.AccountKeeper (AccountKeeper)
import Application.Roles.AccountKeeper qualified as AccountKeeper
import Application.Roles.Authorizer (Authorizer)
import Application.Roles.Authorizer qualified as Authorizer
import Identity.AuthStatus (AuthStatus)
import Identity.LoginPolicy qualified as LoginPolicy
import Identity.SignIn qualified as SignIn
import Kernel.Error (Error)
import Kernel.Event (Event)
import Kernel.Event qualified as Event

browserUnavailable :: Event
browserUnavailable = Event.Status "Could not open a browser; open the link above manually"

present :: (Monad m) => Authorizer m -> Bool -> (Event -> m ()) -> Event -> m ()
present authorizer openBrowser emit event = do
  emit event
  case event of
    Event.Authorization {url} | openBrowser -> do
      opened <- authorizer.openUrl url
      either (const (emit browserUnavailable)) pure opened
    _ -> pure ()

admit :: AccountKeeper m -> Bool -> Either Error ()
admit keeper = LoginPolicy.validate keeper.provider

signIn :: AccountKeeper m -> Bool -> (Event -> m ()) -> m (Either Error AuthStatus)
signIn keeper = keeper.login

run
  :: (Monad m)
  => AccountKeeper m
  -> Authorizer m
  -> Bool
  -> Bool
  -> (Event -> m ())
  -> m (Either Error AuthStatus)
run keeper authorizer deviceCode openBrowser emit = case admit keeper deviceCode of
  Left failure -> pure (Left failure)
  Right () ->
    (>>= SignIn.accept) <$> signIn keeper deviceCode (present authorizer openBrowser emit)
