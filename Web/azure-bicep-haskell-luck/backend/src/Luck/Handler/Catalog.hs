module Luck.Handler.Catalog
    ( catalogH
    ) where

import           Luck.App                  (AppM)
import           Luck.Handler.Util         (runDB)
import           Luck.Repository.Checklist (listItems)
import           Luck.Types.Checklist      (CatalogItem)
import           Luck.Web.Dto              (checklistItemToCatalog)

catalogH :: AppM [CatalogItem]
catalogH = map checklistItemToCatalog <$> runDB listItems
