{- This file was auto-generated from taskboard/v1/task.proto by the proto-lens-protoc program. -}
{-# LANGUAGE ScopedTypeVariables, DataKinds, TypeFamilies, UndecidableInstances, GeneralizedNewtypeDeriving, MultiParamTypeClasses, FlexibleContexts, FlexibleInstances, PatternSynonyms, MagicHash, NoImplicitPrelude, DataKinds, BangPatterns, TypeApplications, OverloadedStrings, DerivingStrategies#-}
{-# OPTIONS_GHC -Wno-unused-imports#-}
{-# OPTIONS_GHC -Wno-duplicate-exports#-}
{-# OPTIONS_GHC -Wno-dodgy-exports#-}
module Proto.Taskboard.V1.Task_Fields where
import qualified Data.ProtoLens.Runtime.Prelude as Prelude
import qualified Data.ProtoLens.Runtime.Data.Int as Data.Int
import qualified Data.ProtoLens.Runtime.Data.Monoid as Data.Monoid
import qualified Data.ProtoLens.Runtime.Data.Word as Data.Word
import qualified Data.ProtoLens.Runtime.Data.ProtoLens as Data.ProtoLens
import qualified Data.ProtoLens.Runtime.Data.ProtoLens.Encoding.Bytes as Data.ProtoLens.Encoding.Bytes
import qualified Data.ProtoLens.Runtime.Data.ProtoLens.Encoding.Growing as Data.ProtoLens.Encoding.Growing
import qualified Data.ProtoLens.Runtime.Data.ProtoLens.Encoding.Parser.Unsafe as Data.ProtoLens.Encoding.Parser.Unsafe
import qualified Data.ProtoLens.Runtime.Data.ProtoLens.Encoding.Wire as Data.ProtoLens.Encoding.Wire
import qualified Data.ProtoLens.Runtime.Data.ProtoLens.Field as Data.ProtoLens.Field
import qualified Data.ProtoLens.Runtime.Data.ProtoLens.Message.Enum as Data.ProtoLens.Message.Enum
import qualified Data.ProtoLens.Runtime.Data.ProtoLens.Service.Types as Data.ProtoLens.Service.Types
import qualified Data.ProtoLens.Runtime.Lens.Family2 as Lens.Family2
import qualified Data.ProtoLens.Runtime.Lens.Family2.Unchecked as Lens.Family2.Unchecked
import qualified Data.ProtoLens.Runtime.Data.Text as Data.Text
import qualified Data.ProtoLens.Runtime.Data.Map as Data.Map
import qualified Data.ProtoLens.Runtime.Data.ByteString as Data.ByteString
import qualified Data.ProtoLens.Runtime.Data.ByteString.Char8 as Data.ByteString.Char8
import qualified Data.ProtoLens.Runtime.Data.Text.Encoding as Data.Text.Encoding
import qualified Data.ProtoLens.Runtime.Data.Vector as Data.Vector
import qualified Data.ProtoLens.Runtime.Data.Vector.Generic as Data.Vector.Generic
import qualified Data.ProtoLens.Runtime.Data.Vector.Unboxed as Data.Vector.Unboxed
import qualified Data.ProtoLens.Runtime.Text.Read as Text.Read
import qualified Proto.Google.Protobuf.Timestamp
commonName ::
  forall f s a.
  (Prelude.Functor f,
   Data.ProtoLens.Field.HasField s "commonName" a) =>
  Lens.Family2.LensLike' f s a
commonName = Data.ProtoLens.Field.field @"commonName"
created ::
  forall f s a.
  (Prelude.Functor f, Data.ProtoLens.Field.HasField s "created" a) =>
  Lens.Family2.LensLike' f s a
created = Data.ProtoLens.Field.field @"created"
createdAt ::
  forall f s a.
  (Prelude.Functor f,
   Data.ProtoLens.Field.HasField s "createdAt" a) =>
  Lens.Family2.LensLike' f s a
createdAt = Data.ProtoLens.Field.field @"createdAt"
createdBy ::
  forall f s a.
  (Prelude.Functor f,
   Data.ProtoLens.Field.HasField s "createdBy" a) =>
  Lens.Family2.LensLike' f s a
createdBy = Data.ProtoLens.Field.field @"createdBy"
deletedId ::
  forall f s a.
  (Prelude.Functor f,
   Data.ProtoLens.Field.HasField s "deletedId" a) =>
  Lens.Family2.LensLike' f s a
deletedId = Data.ProtoLens.Field.field @"deletedId"
expectedVersion ::
  forall f s a.
  (Prelude.Functor f,
   Data.ProtoLens.Field.HasField s "expectedVersion" a) =>
  Lens.Family2.LensLike' f s a
expectedVersion = Data.ProtoLens.Field.field @"expectedVersion"
hasSession ::
  forall f s a.
  (Prelude.Functor f,
   Data.ProtoLens.Field.HasField s "hasSession" a) =>
  Lens.Family2.LensLike' f s a
hasSession = Data.ProtoLens.Field.field @"hasSession"
id ::
  forall f s a.
  (Prelude.Functor f, Data.ProtoLens.Field.HasField s "id" a) =>
  Lens.Family2.LensLike' f s a
id = Data.ProtoLens.Field.field @"id"
maybe'created ::
  forall f s a.
  (Prelude.Functor f,
   Data.ProtoLens.Field.HasField s "maybe'created" a) =>
  Lens.Family2.LensLike' f s a
maybe'created = Data.ProtoLens.Field.field @"maybe'created"
maybe'createdAt ::
  forall f s a.
  (Prelude.Functor f,
   Data.ProtoLens.Field.HasField s "maybe'createdAt" a) =>
  Lens.Family2.LensLike' f s a
maybe'createdAt = Data.ProtoLens.Field.field @"maybe'createdAt"
maybe'deletedId ::
  forall f s a.
  (Prelude.Functor f,
   Data.ProtoLens.Field.HasField s "maybe'deletedId" a) =>
  Lens.Family2.LensLike' f s a
maybe'deletedId = Data.ProtoLens.Field.field @"maybe'deletedId"
maybe'event ::
  forall f s a.
  (Prelude.Functor f,
   Data.ProtoLens.Field.HasField s "maybe'event" a) =>
  Lens.Family2.LensLike' f s a
maybe'event = Data.ProtoLens.Field.field @"maybe'event"
maybe'snapshot ::
  forall f s a.
  (Prelude.Functor f,
   Data.ProtoLens.Field.HasField s "maybe'snapshot" a) =>
  Lens.Family2.LensLike' f s a
maybe'snapshot = Data.ProtoLens.Field.field @"maybe'snapshot"
maybe'task ::
  forall f s a.
  (Prelude.Functor f,
   Data.ProtoLens.Field.HasField s "maybe'task" a) =>
  Lens.Family2.LensLike' f s a
maybe'task = Data.ProtoLens.Field.field @"maybe'task"
maybe'updated ::
  forall f s a.
  (Prelude.Functor f,
   Data.ProtoLens.Field.HasField s "maybe'updated" a) =>
  Lens.Family2.LensLike' f s a
maybe'updated = Data.ProtoLens.Field.field @"maybe'updated"
maybe'updatedAt ::
  forall f s a.
  (Prelude.Functor f,
   Data.ProtoLens.Field.HasField s "maybe'updatedAt" a) =>
  Lens.Family2.LensLike' f s a
maybe'updatedAt = Data.ProtoLens.Field.field @"maybe'updatedAt"
snapshot ::
  forall f s a.
  (Prelude.Functor f,
   Data.ProtoLens.Field.HasField s "snapshot" a) =>
  Lens.Family2.LensLike' f s a
snapshot = Data.ProtoLens.Field.field @"snapshot"
status ::
  forall f s a.
  (Prelude.Functor f, Data.ProtoLens.Field.HasField s "status" a) =>
  Lens.Family2.LensLike' f s a
status = Data.ProtoLens.Field.field @"status"
task ::
  forall f s a.
  (Prelude.Functor f, Data.ProtoLens.Field.HasField s "task" a) =>
  Lens.Family2.LensLike' f s a
task = Data.ProtoLens.Field.field @"task"
tasks ::
  forall f s a.
  (Prelude.Functor f, Data.ProtoLens.Field.HasField s "tasks" a) =>
  Lens.Family2.LensLike' f s a
tasks = Data.ProtoLens.Field.field @"tasks"
title ::
  forall f s a.
  (Prelude.Functor f, Data.ProtoLens.Field.HasField s "title" a) =>
  Lens.Family2.LensLike' f s a
title = Data.ProtoLens.Field.field @"title"
transport ::
  forall f s a.
  (Prelude.Functor f,
   Data.ProtoLens.Field.HasField s "transport" a) =>
  Lens.Family2.LensLike' f s a
transport = Data.ProtoLens.Field.field @"transport"
updated ::
  forall f s a.
  (Prelude.Functor f, Data.ProtoLens.Field.HasField s "updated" a) =>
  Lens.Family2.LensLike' f s a
updated = Data.ProtoLens.Field.field @"updated"
updatedAt ::
  forall f s a.
  (Prelude.Functor f,
   Data.ProtoLens.Field.HasField s "updatedAt" a) =>
  Lens.Family2.LensLike' f s a
updatedAt = Data.ProtoLens.Field.field @"updatedAt"
vec'tasks ::
  forall f s a.
  (Prelude.Functor f,
   Data.ProtoLens.Field.HasField s "vec'tasks" a) =>
  Lens.Family2.LensLike' f s a
vec'tasks = Data.ProtoLens.Field.field @"vec'tasks"
version ::
  forall f s a.
  (Prelude.Functor f, Data.ProtoLens.Field.HasField s "version" a) =>
  Lens.Family2.LensLike' f s a
version = Data.ProtoLens.Field.field @"version"