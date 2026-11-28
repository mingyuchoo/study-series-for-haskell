module Infrastructure.Repositories.DatabaseRepository
  ( initializeDatabase
  , migrateDatabase
  ) where


import Infrastructure.Repositories.Operations.DatabaseOperations (initializeDatabase)


class DatabaseRepository m where
  migrateDatabase :: m ()
