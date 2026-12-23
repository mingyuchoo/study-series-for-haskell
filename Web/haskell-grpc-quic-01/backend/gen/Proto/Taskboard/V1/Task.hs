{- This file was auto-generated from taskboard/v1/task.proto by the proto-lens-protoc program. -}
{-# LANGUAGE ScopedTypeVariables, DataKinds, TypeFamilies, UndecidableInstances, GeneralizedNewtypeDeriving, MultiParamTypeClasses, FlexibleContexts, FlexibleInstances, PatternSynonyms, MagicHash, NoImplicitPrelude, DataKinds, BangPatterns, TypeApplications, OverloadedStrings, DerivingStrategies#-}
{-# OPTIONS_GHC -Wno-unused-imports#-}
{-# OPTIONS_GHC -Wno-duplicate-exports#-}
{-# OPTIONS_GHC -Wno-dodgy-exports#-}
module Proto.Taskboard.V1.Task (
        TaskService(..), ChangeTaskStatusRequest(),
        ChangeTaskStatusResponse(), CreateTaskRequest(),
        CreateTaskResponse(), DeleteTaskRequest(), DeleteTaskResponse(),
        ListTasksRequest(), ListTasksResponse(), SignOutRequest(),
        SignOutResponse(), Task(), TaskSnapshot(), TaskStatus(..),
        TaskStatus(), TaskStatus'UnrecognizedValue, WatchTasksRequest(),
        WatchTasksResponse(), WatchTasksResponse'Event(..),
        _WatchTasksResponse'Snapshot, _WatchTasksResponse'Created,
        _WatchTasksResponse'Updated, _WatchTasksResponse'DeletedId,
        WhoAmIRequest(), WhoAmIResponse()
    ) where
import qualified Data.ProtoLens.Runtime.Control.DeepSeq as Control.DeepSeq
import qualified Data.ProtoLens.Runtime.Data.ProtoLens.Prism as Data.ProtoLens.Prism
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
{- | Fields :
     
         * 'Proto.Taskboard.V1.Task_Fields.id' @:: Lens' ChangeTaskStatusRequest Data.Text.Text@
         * 'Proto.Taskboard.V1.Task_Fields.status' @:: Lens' ChangeTaskStatusRequest TaskStatus@
         * 'Proto.Taskboard.V1.Task_Fields.expectedVersion' @:: Lens' ChangeTaskStatusRequest Data.Word.Word32@ -}
data ChangeTaskStatusRequest
  = ChangeTaskStatusRequest'_constructor {_ChangeTaskStatusRequest'id :: !Data.Text.Text,
                                          _ChangeTaskStatusRequest'status :: !TaskStatus,
                                          _ChangeTaskStatusRequest'expectedVersion :: !Data.Word.Word32,
                                          _ChangeTaskStatusRequest'_unknownFields :: !Data.ProtoLens.FieldSet}
  deriving stock (Prelude.Eq, Prelude.Ord)
instance Prelude.Show ChangeTaskStatusRequest where
  showsPrec _ __x __s
    = Prelude.showChar
        '{'
        (Prelude.showString
           (Data.ProtoLens.showMessageShort __x) (Prelude.showChar '}' __s))
instance Data.ProtoLens.Field.HasField ChangeTaskStatusRequest "id" Data.Text.Text where
  fieldOf _
    = (Prelude..)
        (Lens.Family2.Unchecked.lens
           _ChangeTaskStatusRequest'id
           (\ x__ y__ -> x__ {_ChangeTaskStatusRequest'id = y__}))
        Prelude.id
instance Data.ProtoLens.Field.HasField ChangeTaskStatusRequest "status" TaskStatus where
  fieldOf _
    = (Prelude..)
        (Lens.Family2.Unchecked.lens
           _ChangeTaskStatusRequest'status
           (\ x__ y__ -> x__ {_ChangeTaskStatusRequest'status = y__}))
        Prelude.id
instance Data.ProtoLens.Field.HasField ChangeTaskStatusRequest "expectedVersion" Data.Word.Word32 where
  fieldOf _
    = (Prelude..)
        (Lens.Family2.Unchecked.lens
           _ChangeTaskStatusRequest'expectedVersion
           (\ x__ y__
              -> x__ {_ChangeTaskStatusRequest'expectedVersion = y__}))
        Prelude.id
instance Data.ProtoLens.Message ChangeTaskStatusRequest where
  messageName _
    = Data.Text.pack "taskboard.v1.ChangeTaskStatusRequest"
  packedMessageDescriptor _
    = "\n\
      \\ETBChangeTaskStatusRequest\DC2\SO\n\
      \\STXid\CAN\SOH \SOH(\tR\STXid\DC20\n\
      \\ACKstatus\CAN\STX \SOH(\SO2\CAN.taskboard.v1.TaskStatusR\ACKstatus\DC2)\n\
      \\DLEexpected_version\CAN\ETX \SOH(\rR\SIexpectedVersion"
  packedFileDescriptor _ = packedFileDescriptor
  fieldsByTag
    = let
        id__field_descriptor
          = Data.ProtoLens.FieldDescriptor
              "id"
              (Data.ProtoLens.ScalarField Data.ProtoLens.StringField ::
                 Data.ProtoLens.FieldTypeDescriptor Data.Text.Text)
              (Data.ProtoLens.PlainField
                 Data.ProtoLens.Optional (Data.ProtoLens.Field.field @"id")) ::
              Data.ProtoLens.FieldDescriptor ChangeTaskStatusRequest
        status__field_descriptor
          = Data.ProtoLens.FieldDescriptor
              "status"
              (Data.ProtoLens.ScalarField Data.ProtoLens.EnumField ::
                 Data.ProtoLens.FieldTypeDescriptor TaskStatus)
              (Data.ProtoLens.PlainField
                 Data.ProtoLens.Optional (Data.ProtoLens.Field.field @"status")) ::
              Data.ProtoLens.FieldDescriptor ChangeTaskStatusRequest
        expectedVersion__field_descriptor
          = Data.ProtoLens.FieldDescriptor
              "expected_version"
              (Data.ProtoLens.ScalarField Data.ProtoLens.UInt32Field ::
                 Data.ProtoLens.FieldTypeDescriptor Data.Word.Word32)
              (Data.ProtoLens.PlainField
                 Data.ProtoLens.Optional
                 (Data.ProtoLens.Field.field @"expectedVersion")) ::
              Data.ProtoLens.FieldDescriptor ChangeTaskStatusRequest
      in
        Data.Map.fromList
          [(Data.ProtoLens.Tag 1, id__field_descriptor),
           (Data.ProtoLens.Tag 2, status__field_descriptor),
           (Data.ProtoLens.Tag 3, expectedVersion__field_descriptor)]
  unknownFields
    = Lens.Family2.Unchecked.lens
        _ChangeTaskStatusRequest'_unknownFields
        (\ x__ y__ -> x__ {_ChangeTaskStatusRequest'_unknownFields = y__})
  defMessage
    = ChangeTaskStatusRequest'_constructor
        {_ChangeTaskStatusRequest'id = Data.ProtoLens.fieldDefault,
         _ChangeTaskStatusRequest'status = Data.ProtoLens.fieldDefault,
         _ChangeTaskStatusRequest'expectedVersion = Data.ProtoLens.fieldDefault,
         _ChangeTaskStatusRequest'_unknownFields = []}
  parseMessage
    = let
        loop ::
          ChangeTaskStatusRequest
          -> Data.ProtoLens.Encoding.Bytes.Parser ChangeTaskStatusRequest
        loop x
          = do end <- Data.ProtoLens.Encoding.Bytes.atEnd
               if end then
                   do (let missing = []
                       in
                         if Prelude.null missing then
                             Prelude.return ()
                         else
                             Prelude.fail
                               ((Prelude.++)
                                  "Missing required fields: "
                                  (Prelude.show (missing :: [Prelude.String]))))
                      Prelude.return
                        (Lens.Family2.over
                           Data.ProtoLens.unknownFields (\ !t -> Prelude.reverse t) x)
               else
                   do tag <- Data.ProtoLens.Encoding.Bytes.getVarInt
                      case tag of
                        10
                          -> do y <- (Data.ProtoLens.Encoding.Bytes.<?>)
                                       (do len <- Data.ProtoLens.Encoding.Bytes.getVarInt
                                           Data.ProtoLens.Encoding.Bytes.getText
                                             (Prelude.fromIntegral len))
                                       "id"
                                loop (Lens.Family2.set (Data.ProtoLens.Field.field @"id") y x)
                        16
                          -> do y <- (Data.ProtoLens.Encoding.Bytes.<?>)
                                       (Prelude.fmap
                                          Prelude.toEnum
                                          (Prelude.fmap
                                             Prelude.fromIntegral
                                             Data.ProtoLens.Encoding.Bytes.getVarInt))
                                       "status"
                                loop (Lens.Family2.set (Data.ProtoLens.Field.field @"status") y x)
                        24
                          -> do y <- (Data.ProtoLens.Encoding.Bytes.<?>)
                                       (Prelude.fmap
                                          Prelude.fromIntegral
                                          Data.ProtoLens.Encoding.Bytes.getVarInt)
                                       "expected_version"
                                loop
                                  (Lens.Family2.set
                                     (Data.ProtoLens.Field.field @"expectedVersion") y x)
                        wire
                          -> do !y <- Data.ProtoLens.Encoding.Wire.parseTaggedValueFromWire
                                        wire
                                loop
                                  (Lens.Family2.over
                                     Data.ProtoLens.unknownFields (\ !t -> (:) y t) x)
      in
        (Data.ProtoLens.Encoding.Bytes.<?>)
          (do loop Data.ProtoLens.defMessage) "ChangeTaskStatusRequest"
  buildMessage
    = \ _x
        -> (Data.Monoid.<>)
             (let _v = Lens.Family2.view (Data.ProtoLens.Field.field @"id") _x
              in
                if (Prelude.==) _v Data.ProtoLens.fieldDefault then
                    Data.Monoid.mempty
                else
                    (Data.Monoid.<>)
                      (Data.ProtoLens.Encoding.Bytes.putVarInt 10)
                      ((Prelude..)
                         (\ bs
                            -> (Data.Monoid.<>)
                                 (Data.ProtoLens.Encoding.Bytes.putVarInt
                                    (Prelude.fromIntegral (Data.ByteString.length bs)))
                                 (Data.ProtoLens.Encoding.Bytes.putBytes bs))
                         Data.Text.Encoding.encodeUtf8 _v))
             ((Data.Monoid.<>)
                (let
                   _v = Lens.Family2.view (Data.ProtoLens.Field.field @"status") _x
                 in
                   if (Prelude.==) _v Data.ProtoLens.fieldDefault then
                       Data.Monoid.mempty
                   else
                       (Data.Monoid.<>)
                         (Data.ProtoLens.Encoding.Bytes.putVarInt 16)
                         ((Prelude..)
                            ((Prelude..)
                               Data.ProtoLens.Encoding.Bytes.putVarInt Prelude.fromIntegral)
                            Prelude.fromEnum _v))
                ((Data.Monoid.<>)
                   (let
                      _v
                        = Lens.Family2.view
                            (Data.ProtoLens.Field.field @"expectedVersion") _x
                    in
                      if (Prelude.==) _v Data.ProtoLens.fieldDefault then
                          Data.Monoid.mempty
                      else
                          (Data.Monoid.<>)
                            (Data.ProtoLens.Encoding.Bytes.putVarInt 24)
                            ((Prelude..)
                               Data.ProtoLens.Encoding.Bytes.putVarInt Prelude.fromIntegral _v))
                   (Data.ProtoLens.Encoding.Wire.buildFieldSet
                      (Lens.Family2.view Data.ProtoLens.unknownFields _x))))
instance Control.DeepSeq.NFData ChangeTaskStatusRequest where
  rnf
    = \ x__
        -> Control.DeepSeq.deepseq
             (_ChangeTaskStatusRequest'_unknownFields x__)
             (Control.DeepSeq.deepseq
                (_ChangeTaskStatusRequest'id x__)
                (Control.DeepSeq.deepseq
                   (_ChangeTaskStatusRequest'status x__)
                   (Control.DeepSeq.deepseq
                      (_ChangeTaskStatusRequest'expectedVersion x__) ())))
{- | Fields :
     
         * 'Proto.Taskboard.V1.Task_Fields.task' @:: Lens' ChangeTaskStatusResponse Task@
         * 'Proto.Taskboard.V1.Task_Fields.maybe'task' @:: Lens' ChangeTaskStatusResponse (Prelude.Maybe Task)@ -}
data ChangeTaskStatusResponse
  = ChangeTaskStatusResponse'_constructor {_ChangeTaskStatusResponse'task :: !(Prelude.Maybe Task),
                                           _ChangeTaskStatusResponse'_unknownFields :: !Data.ProtoLens.FieldSet}
  deriving stock (Prelude.Eq, Prelude.Ord)
instance Prelude.Show ChangeTaskStatusResponse where
  showsPrec _ __x __s
    = Prelude.showChar
        '{'
        (Prelude.showString
           (Data.ProtoLens.showMessageShort __x) (Prelude.showChar '}' __s))
instance Data.ProtoLens.Field.HasField ChangeTaskStatusResponse "task" Task where
  fieldOf _
    = (Prelude..)
        (Lens.Family2.Unchecked.lens
           _ChangeTaskStatusResponse'task
           (\ x__ y__ -> x__ {_ChangeTaskStatusResponse'task = y__}))
        (Data.ProtoLens.maybeLens Data.ProtoLens.defMessage)
instance Data.ProtoLens.Field.HasField ChangeTaskStatusResponse "maybe'task" (Prelude.Maybe Task) where
  fieldOf _
    = (Prelude..)
        (Lens.Family2.Unchecked.lens
           _ChangeTaskStatusResponse'task
           (\ x__ y__ -> x__ {_ChangeTaskStatusResponse'task = y__}))
        Prelude.id
instance Data.ProtoLens.Message ChangeTaskStatusResponse where
  messageName _
    = Data.Text.pack "taskboard.v1.ChangeTaskStatusResponse"
  packedMessageDescriptor _
    = "\n\
      \\CANChangeTaskStatusResponse\DC2&\n\
      \\EOTtask\CAN\SOH \SOH(\v2\DC2.taskboard.v1.TaskR\EOTtask"
  packedFileDescriptor _ = packedFileDescriptor
  fieldsByTag
    = let
        task__field_descriptor
          = Data.ProtoLens.FieldDescriptor
              "task"
              (Data.ProtoLens.MessageField Data.ProtoLens.MessageType ::
                 Data.ProtoLens.FieldTypeDescriptor Task)
              (Data.ProtoLens.OptionalField
                 (Data.ProtoLens.Field.field @"maybe'task")) ::
              Data.ProtoLens.FieldDescriptor ChangeTaskStatusResponse
      in
        Data.Map.fromList [(Data.ProtoLens.Tag 1, task__field_descriptor)]
  unknownFields
    = Lens.Family2.Unchecked.lens
        _ChangeTaskStatusResponse'_unknownFields
        (\ x__ y__ -> x__ {_ChangeTaskStatusResponse'_unknownFields = y__})
  defMessage
    = ChangeTaskStatusResponse'_constructor
        {_ChangeTaskStatusResponse'task = Prelude.Nothing,
         _ChangeTaskStatusResponse'_unknownFields = []}
  parseMessage
    = let
        loop ::
          ChangeTaskStatusResponse
          -> Data.ProtoLens.Encoding.Bytes.Parser ChangeTaskStatusResponse
        loop x
          = do end <- Data.ProtoLens.Encoding.Bytes.atEnd
               if end then
                   do (let missing = []
                       in
                         if Prelude.null missing then
                             Prelude.return ()
                         else
                             Prelude.fail
                               ((Prelude.++)
                                  "Missing required fields: "
                                  (Prelude.show (missing :: [Prelude.String]))))
                      Prelude.return
                        (Lens.Family2.over
                           Data.ProtoLens.unknownFields (\ !t -> Prelude.reverse t) x)
               else
                   do tag <- Data.ProtoLens.Encoding.Bytes.getVarInt
                      case tag of
                        10
                          -> do y <- (Data.ProtoLens.Encoding.Bytes.<?>)
                                       (do len <- Data.ProtoLens.Encoding.Bytes.getVarInt
                                           Data.ProtoLens.Encoding.Bytes.isolate
                                             (Prelude.fromIntegral len) Data.ProtoLens.parseMessage)
                                       "task"
                                loop (Lens.Family2.set (Data.ProtoLens.Field.field @"task") y x)
                        wire
                          -> do !y <- Data.ProtoLens.Encoding.Wire.parseTaggedValueFromWire
                                        wire
                                loop
                                  (Lens.Family2.over
                                     Data.ProtoLens.unknownFields (\ !t -> (:) y t) x)
      in
        (Data.ProtoLens.Encoding.Bytes.<?>)
          (do loop Data.ProtoLens.defMessage) "ChangeTaskStatusResponse"
  buildMessage
    = \ _x
        -> (Data.Monoid.<>)
             (case
                  Lens.Family2.view (Data.ProtoLens.Field.field @"maybe'task") _x
              of
                Prelude.Nothing -> Data.Monoid.mempty
                (Prelude.Just _v)
                  -> (Data.Monoid.<>)
                       (Data.ProtoLens.Encoding.Bytes.putVarInt 10)
                       ((Prelude..)
                          (\ bs
                             -> (Data.Monoid.<>)
                                  (Data.ProtoLens.Encoding.Bytes.putVarInt
                                     (Prelude.fromIntegral (Data.ByteString.length bs)))
                                  (Data.ProtoLens.Encoding.Bytes.putBytes bs))
                          Data.ProtoLens.encodeMessage _v))
             (Data.ProtoLens.Encoding.Wire.buildFieldSet
                (Lens.Family2.view Data.ProtoLens.unknownFields _x))
instance Control.DeepSeq.NFData ChangeTaskStatusResponse where
  rnf
    = \ x__
        -> Control.DeepSeq.deepseq
             (_ChangeTaskStatusResponse'_unknownFields x__)
             (Control.DeepSeq.deepseq (_ChangeTaskStatusResponse'task x__) ())
{- | Fields :
     
         * 'Proto.Taskboard.V1.Task_Fields.title' @:: Lens' CreateTaskRequest Data.Text.Text@ -}
data CreateTaskRequest
  = CreateTaskRequest'_constructor {_CreateTaskRequest'title :: !Data.Text.Text,
                                    _CreateTaskRequest'_unknownFields :: !Data.ProtoLens.FieldSet}
  deriving stock (Prelude.Eq, Prelude.Ord)
instance Prelude.Show CreateTaskRequest where
  showsPrec _ __x __s
    = Prelude.showChar
        '{'
        (Prelude.showString
           (Data.ProtoLens.showMessageShort __x) (Prelude.showChar '}' __s))
instance Data.ProtoLens.Field.HasField CreateTaskRequest "title" Data.Text.Text where
  fieldOf _
    = (Prelude..)
        (Lens.Family2.Unchecked.lens
           _CreateTaskRequest'title
           (\ x__ y__ -> x__ {_CreateTaskRequest'title = y__}))
        Prelude.id
instance Data.ProtoLens.Message CreateTaskRequest where
  messageName _ = Data.Text.pack "taskboard.v1.CreateTaskRequest"
  packedMessageDescriptor _
    = "\n\
      \\DC1CreateTaskRequest\DC2\DC4\n\
      \\ENQtitle\CAN\SOH \SOH(\tR\ENQtitle"
  packedFileDescriptor _ = packedFileDescriptor
  fieldsByTag
    = let
        title__field_descriptor
          = Data.ProtoLens.FieldDescriptor
              "title"
              (Data.ProtoLens.ScalarField Data.ProtoLens.StringField ::
                 Data.ProtoLens.FieldTypeDescriptor Data.Text.Text)
              (Data.ProtoLens.PlainField
                 Data.ProtoLens.Optional (Data.ProtoLens.Field.field @"title")) ::
              Data.ProtoLens.FieldDescriptor CreateTaskRequest
      in
        Data.Map.fromList [(Data.ProtoLens.Tag 1, title__field_descriptor)]
  unknownFields
    = Lens.Family2.Unchecked.lens
        _CreateTaskRequest'_unknownFields
        (\ x__ y__ -> x__ {_CreateTaskRequest'_unknownFields = y__})
  defMessage
    = CreateTaskRequest'_constructor
        {_CreateTaskRequest'title = Data.ProtoLens.fieldDefault,
         _CreateTaskRequest'_unknownFields = []}
  parseMessage
    = let
        loop ::
          CreateTaskRequest
          -> Data.ProtoLens.Encoding.Bytes.Parser CreateTaskRequest
        loop x
          = do end <- Data.ProtoLens.Encoding.Bytes.atEnd
               if end then
                   do (let missing = []
                       in
                         if Prelude.null missing then
                             Prelude.return ()
                         else
                             Prelude.fail
                               ((Prelude.++)
                                  "Missing required fields: "
                                  (Prelude.show (missing :: [Prelude.String]))))
                      Prelude.return
                        (Lens.Family2.over
                           Data.ProtoLens.unknownFields (\ !t -> Prelude.reverse t) x)
               else
                   do tag <- Data.ProtoLens.Encoding.Bytes.getVarInt
                      case tag of
                        10
                          -> do y <- (Data.ProtoLens.Encoding.Bytes.<?>)
                                       (do len <- Data.ProtoLens.Encoding.Bytes.getVarInt
                                           Data.ProtoLens.Encoding.Bytes.getText
                                             (Prelude.fromIntegral len))
                                       "title"
                                loop (Lens.Family2.set (Data.ProtoLens.Field.field @"title") y x)
                        wire
                          -> do !y <- Data.ProtoLens.Encoding.Wire.parseTaggedValueFromWire
                                        wire
                                loop
                                  (Lens.Family2.over
                                     Data.ProtoLens.unknownFields (\ !t -> (:) y t) x)
      in
        (Data.ProtoLens.Encoding.Bytes.<?>)
          (do loop Data.ProtoLens.defMessage) "CreateTaskRequest"
  buildMessage
    = \ _x
        -> (Data.Monoid.<>)
             (let
                _v = Lens.Family2.view (Data.ProtoLens.Field.field @"title") _x
              in
                if (Prelude.==) _v Data.ProtoLens.fieldDefault then
                    Data.Monoid.mempty
                else
                    (Data.Monoid.<>)
                      (Data.ProtoLens.Encoding.Bytes.putVarInt 10)
                      ((Prelude..)
                         (\ bs
                            -> (Data.Monoid.<>)
                                 (Data.ProtoLens.Encoding.Bytes.putVarInt
                                    (Prelude.fromIntegral (Data.ByteString.length bs)))
                                 (Data.ProtoLens.Encoding.Bytes.putBytes bs))
                         Data.Text.Encoding.encodeUtf8 _v))
             (Data.ProtoLens.Encoding.Wire.buildFieldSet
                (Lens.Family2.view Data.ProtoLens.unknownFields _x))
instance Control.DeepSeq.NFData CreateTaskRequest where
  rnf
    = \ x__
        -> Control.DeepSeq.deepseq
             (_CreateTaskRequest'_unknownFields x__)
             (Control.DeepSeq.deepseq (_CreateTaskRequest'title x__) ())
{- | Fields :
     
         * 'Proto.Taskboard.V1.Task_Fields.task' @:: Lens' CreateTaskResponse Task@
         * 'Proto.Taskboard.V1.Task_Fields.maybe'task' @:: Lens' CreateTaskResponse (Prelude.Maybe Task)@ -}
data CreateTaskResponse
  = CreateTaskResponse'_constructor {_CreateTaskResponse'task :: !(Prelude.Maybe Task),
                                     _CreateTaskResponse'_unknownFields :: !Data.ProtoLens.FieldSet}
  deriving stock (Prelude.Eq, Prelude.Ord)
instance Prelude.Show CreateTaskResponse where
  showsPrec _ __x __s
    = Prelude.showChar
        '{'
        (Prelude.showString
           (Data.ProtoLens.showMessageShort __x) (Prelude.showChar '}' __s))
instance Data.ProtoLens.Field.HasField CreateTaskResponse "task" Task where
  fieldOf _
    = (Prelude..)
        (Lens.Family2.Unchecked.lens
           _CreateTaskResponse'task
           (\ x__ y__ -> x__ {_CreateTaskResponse'task = y__}))
        (Data.ProtoLens.maybeLens Data.ProtoLens.defMessage)
instance Data.ProtoLens.Field.HasField CreateTaskResponse "maybe'task" (Prelude.Maybe Task) where
  fieldOf _
    = (Prelude..)
        (Lens.Family2.Unchecked.lens
           _CreateTaskResponse'task
           (\ x__ y__ -> x__ {_CreateTaskResponse'task = y__}))
        Prelude.id
instance Data.ProtoLens.Message CreateTaskResponse where
  messageName _ = Data.Text.pack "taskboard.v1.CreateTaskResponse"
  packedMessageDescriptor _
    = "\n\
      \\DC2CreateTaskResponse\DC2&\n\
      \\EOTtask\CAN\SOH \SOH(\v2\DC2.taskboard.v1.TaskR\EOTtask"
  packedFileDescriptor _ = packedFileDescriptor
  fieldsByTag
    = let
        task__field_descriptor
          = Data.ProtoLens.FieldDescriptor
              "task"
              (Data.ProtoLens.MessageField Data.ProtoLens.MessageType ::
                 Data.ProtoLens.FieldTypeDescriptor Task)
              (Data.ProtoLens.OptionalField
                 (Data.ProtoLens.Field.field @"maybe'task")) ::
              Data.ProtoLens.FieldDescriptor CreateTaskResponse
      in
        Data.Map.fromList [(Data.ProtoLens.Tag 1, task__field_descriptor)]
  unknownFields
    = Lens.Family2.Unchecked.lens
        _CreateTaskResponse'_unknownFields
        (\ x__ y__ -> x__ {_CreateTaskResponse'_unknownFields = y__})
  defMessage
    = CreateTaskResponse'_constructor
        {_CreateTaskResponse'task = Prelude.Nothing,
         _CreateTaskResponse'_unknownFields = []}
  parseMessage
    = let
        loop ::
          CreateTaskResponse
          -> Data.ProtoLens.Encoding.Bytes.Parser CreateTaskResponse
        loop x
          = do end <- Data.ProtoLens.Encoding.Bytes.atEnd
               if end then
                   do (let missing = []
                       in
                         if Prelude.null missing then
                             Prelude.return ()
                         else
                             Prelude.fail
                               ((Prelude.++)
                                  "Missing required fields: "
                                  (Prelude.show (missing :: [Prelude.String]))))
                      Prelude.return
                        (Lens.Family2.over
                           Data.ProtoLens.unknownFields (\ !t -> Prelude.reverse t) x)
               else
                   do tag <- Data.ProtoLens.Encoding.Bytes.getVarInt
                      case tag of
                        10
                          -> do y <- (Data.ProtoLens.Encoding.Bytes.<?>)
                                       (do len <- Data.ProtoLens.Encoding.Bytes.getVarInt
                                           Data.ProtoLens.Encoding.Bytes.isolate
                                             (Prelude.fromIntegral len) Data.ProtoLens.parseMessage)
                                       "task"
                                loop (Lens.Family2.set (Data.ProtoLens.Field.field @"task") y x)
                        wire
                          -> do !y <- Data.ProtoLens.Encoding.Wire.parseTaggedValueFromWire
                                        wire
                                loop
                                  (Lens.Family2.over
                                     Data.ProtoLens.unknownFields (\ !t -> (:) y t) x)
      in
        (Data.ProtoLens.Encoding.Bytes.<?>)
          (do loop Data.ProtoLens.defMessage) "CreateTaskResponse"
  buildMessage
    = \ _x
        -> (Data.Monoid.<>)
             (case
                  Lens.Family2.view (Data.ProtoLens.Field.field @"maybe'task") _x
              of
                Prelude.Nothing -> Data.Monoid.mempty
                (Prelude.Just _v)
                  -> (Data.Monoid.<>)
                       (Data.ProtoLens.Encoding.Bytes.putVarInt 10)
                       ((Prelude..)
                          (\ bs
                             -> (Data.Monoid.<>)
                                  (Data.ProtoLens.Encoding.Bytes.putVarInt
                                     (Prelude.fromIntegral (Data.ByteString.length bs)))
                                  (Data.ProtoLens.Encoding.Bytes.putBytes bs))
                          Data.ProtoLens.encodeMessage _v))
             (Data.ProtoLens.Encoding.Wire.buildFieldSet
                (Lens.Family2.view Data.ProtoLens.unknownFields _x))
instance Control.DeepSeq.NFData CreateTaskResponse where
  rnf
    = \ x__
        -> Control.DeepSeq.deepseq
             (_CreateTaskResponse'_unknownFields x__)
             (Control.DeepSeq.deepseq (_CreateTaskResponse'task x__) ())
{- | Fields :
     
         * 'Proto.Taskboard.V1.Task_Fields.id' @:: Lens' DeleteTaskRequest Data.Text.Text@ -}
data DeleteTaskRequest
  = DeleteTaskRequest'_constructor {_DeleteTaskRequest'id :: !Data.Text.Text,
                                    _DeleteTaskRequest'_unknownFields :: !Data.ProtoLens.FieldSet}
  deriving stock (Prelude.Eq, Prelude.Ord)
instance Prelude.Show DeleteTaskRequest where
  showsPrec _ __x __s
    = Prelude.showChar
        '{'
        (Prelude.showString
           (Data.ProtoLens.showMessageShort __x) (Prelude.showChar '}' __s))
instance Data.ProtoLens.Field.HasField DeleteTaskRequest "id" Data.Text.Text where
  fieldOf _
    = (Prelude..)
        (Lens.Family2.Unchecked.lens
           _DeleteTaskRequest'id
           (\ x__ y__ -> x__ {_DeleteTaskRequest'id = y__}))
        Prelude.id
instance Data.ProtoLens.Message DeleteTaskRequest where
  messageName _ = Data.Text.pack "taskboard.v1.DeleteTaskRequest"
  packedMessageDescriptor _
    = "\n\
      \\DC1DeleteTaskRequest\DC2\SO\n\
      \\STXid\CAN\SOH \SOH(\tR\STXid"
  packedFileDescriptor _ = packedFileDescriptor
  fieldsByTag
    = let
        id__field_descriptor
          = Data.ProtoLens.FieldDescriptor
              "id"
              (Data.ProtoLens.ScalarField Data.ProtoLens.StringField ::
                 Data.ProtoLens.FieldTypeDescriptor Data.Text.Text)
              (Data.ProtoLens.PlainField
                 Data.ProtoLens.Optional (Data.ProtoLens.Field.field @"id")) ::
              Data.ProtoLens.FieldDescriptor DeleteTaskRequest
      in Data.Map.fromList [(Data.ProtoLens.Tag 1, id__field_descriptor)]
  unknownFields
    = Lens.Family2.Unchecked.lens
        _DeleteTaskRequest'_unknownFields
        (\ x__ y__ -> x__ {_DeleteTaskRequest'_unknownFields = y__})
  defMessage
    = DeleteTaskRequest'_constructor
        {_DeleteTaskRequest'id = Data.ProtoLens.fieldDefault,
         _DeleteTaskRequest'_unknownFields = []}
  parseMessage
    = let
        loop ::
          DeleteTaskRequest
          -> Data.ProtoLens.Encoding.Bytes.Parser DeleteTaskRequest
        loop x
          = do end <- Data.ProtoLens.Encoding.Bytes.atEnd
               if end then
                   do (let missing = []
                       in
                         if Prelude.null missing then
                             Prelude.return ()
                         else
                             Prelude.fail
                               ((Prelude.++)
                                  "Missing required fields: "
                                  (Prelude.show (missing :: [Prelude.String]))))
                      Prelude.return
                        (Lens.Family2.over
                           Data.ProtoLens.unknownFields (\ !t -> Prelude.reverse t) x)
               else
                   do tag <- Data.ProtoLens.Encoding.Bytes.getVarInt
                      case tag of
                        10
                          -> do y <- (Data.ProtoLens.Encoding.Bytes.<?>)
                                       (do len <- Data.ProtoLens.Encoding.Bytes.getVarInt
                                           Data.ProtoLens.Encoding.Bytes.getText
                                             (Prelude.fromIntegral len))
                                       "id"
                                loop (Lens.Family2.set (Data.ProtoLens.Field.field @"id") y x)
                        wire
                          -> do !y <- Data.ProtoLens.Encoding.Wire.parseTaggedValueFromWire
                                        wire
                                loop
                                  (Lens.Family2.over
                                     Data.ProtoLens.unknownFields (\ !t -> (:) y t) x)
      in
        (Data.ProtoLens.Encoding.Bytes.<?>)
          (do loop Data.ProtoLens.defMessage) "DeleteTaskRequest"
  buildMessage
    = \ _x
        -> (Data.Monoid.<>)
             (let _v = Lens.Family2.view (Data.ProtoLens.Field.field @"id") _x
              in
                if (Prelude.==) _v Data.ProtoLens.fieldDefault then
                    Data.Monoid.mempty
                else
                    (Data.Monoid.<>)
                      (Data.ProtoLens.Encoding.Bytes.putVarInt 10)
                      ((Prelude..)
                         (\ bs
                            -> (Data.Monoid.<>)
                                 (Data.ProtoLens.Encoding.Bytes.putVarInt
                                    (Prelude.fromIntegral (Data.ByteString.length bs)))
                                 (Data.ProtoLens.Encoding.Bytes.putBytes bs))
                         Data.Text.Encoding.encodeUtf8 _v))
             (Data.ProtoLens.Encoding.Wire.buildFieldSet
                (Lens.Family2.view Data.ProtoLens.unknownFields _x))
instance Control.DeepSeq.NFData DeleteTaskRequest where
  rnf
    = \ x__
        -> Control.DeepSeq.deepseq
             (_DeleteTaskRequest'_unknownFields x__)
             (Control.DeepSeq.deepseq (_DeleteTaskRequest'id x__) ())
{- | Fields :
      -}
data DeleteTaskResponse
  = DeleteTaskResponse'_constructor {_DeleteTaskResponse'_unknownFields :: !Data.ProtoLens.FieldSet}
  deriving stock (Prelude.Eq, Prelude.Ord)
instance Prelude.Show DeleteTaskResponse where
  showsPrec _ __x __s
    = Prelude.showChar
        '{'
        (Prelude.showString
           (Data.ProtoLens.showMessageShort __x) (Prelude.showChar '}' __s))
instance Data.ProtoLens.Message DeleteTaskResponse where
  messageName _ = Data.Text.pack "taskboard.v1.DeleteTaskResponse"
  packedMessageDescriptor _
    = "\n\
      \\DC2DeleteTaskResponse"
  packedFileDescriptor _ = packedFileDescriptor
  fieldsByTag = let in Data.Map.fromList []
  unknownFields
    = Lens.Family2.Unchecked.lens
        _DeleteTaskResponse'_unknownFields
        (\ x__ y__ -> x__ {_DeleteTaskResponse'_unknownFields = y__})
  defMessage
    = DeleteTaskResponse'_constructor
        {_DeleteTaskResponse'_unknownFields = []}
  parseMessage
    = let
        loop ::
          DeleteTaskResponse
          -> Data.ProtoLens.Encoding.Bytes.Parser DeleteTaskResponse
        loop x
          = do end <- Data.ProtoLens.Encoding.Bytes.atEnd
               if end then
                   do (let missing = []
                       in
                         if Prelude.null missing then
                             Prelude.return ()
                         else
                             Prelude.fail
                               ((Prelude.++)
                                  "Missing required fields: "
                                  (Prelude.show (missing :: [Prelude.String]))))
                      Prelude.return
                        (Lens.Family2.over
                           Data.ProtoLens.unknownFields (\ !t -> Prelude.reverse t) x)
               else
                   do tag <- Data.ProtoLens.Encoding.Bytes.getVarInt
                      case tag of
                        wire
                          -> do !y <- Data.ProtoLens.Encoding.Wire.parseTaggedValueFromWire
                                        wire
                                loop
                                  (Lens.Family2.over
                                     Data.ProtoLens.unknownFields (\ !t -> (:) y t) x)
      in
        (Data.ProtoLens.Encoding.Bytes.<?>)
          (do loop Data.ProtoLens.defMessage) "DeleteTaskResponse"
  buildMessage
    = \ _x
        -> Data.ProtoLens.Encoding.Wire.buildFieldSet
             (Lens.Family2.view Data.ProtoLens.unknownFields _x)
instance Control.DeepSeq.NFData DeleteTaskResponse where
  rnf
    = \ x__
        -> Control.DeepSeq.deepseq
             (_DeleteTaskResponse'_unknownFields x__) ()
{- | Fields :
      -}
data ListTasksRequest
  = ListTasksRequest'_constructor {_ListTasksRequest'_unknownFields :: !Data.ProtoLens.FieldSet}
  deriving stock (Prelude.Eq, Prelude.Ord)
instance Prelude.Show ListTasksRequest where
  showsPrec _ __x __s
    = Prelude.showChar
        '{'
        (Prelude.showString
           (Data.ProtoLens.showMessageShort __x) (Prelude.showChar '}' __s))
instance Data.ProtoLens.Message ListTasksRequest where
  messageName _ = Data.Text.pack "taskboard.v1.ListTasksRequest"
  packedMessageDescriptor _
    = "\n\
      \\DLEListTasksRequest"
  packedFileDescriptor _ = packedFileDescriptor
  fieldsByTag = let in Data.Map.fromList []
  unknownFields
    = Lens.Family2.Unchecked.lens
        _ListTasksRequest'_unknownFields
        (\ x__ y__ -> x__ {_ListTasksRequest'_unknownFields = y__})
  defMessage
    = ListTasksRequest'_constructor
        {_ListTasksRequest'_unknownFields = []}
  parseMessage
    = let
        loop ::
          ListTasksRequest
          -> Data.ProtoLens.Encoding.Bytes.Parser ListTasksRequest
        loop x
          = do end <- Data.ProtoLens.Encoding.Bytes.atEnd
               if end then
                   do (let missing = []
                       in
                         if Prelude.null missing then
                             Prelude.return ()
                         else
                             Prelude.fail
                               ((Prelude.++)
                                  "Missing required fields: "
                                  (Prelude.show (missing :: [Prelude.String]))))
                      Prelude.return
                        (Lens.Family2.over
                           Data.ProtoLens.unknownFields (\ !t -> Prelude.reverse t) x)
               else
                   do tag <- Data.ProtoLens.Encoding.Bytes.getVarInt
                      case tag of
                        wire
                          -> do !y <- Data.ProtoLens.Encoding.Wire.parseTaggedValueFromWire
                                        wire
                                loop
                                  (Lens.Family2.over
                                     Data.ProtoLens.unknownFields (\ !t -> (:) y t) x)
      in
        (Data.ProtoLens.Encoding.Bytes.<?>)
          (do loop Data.ProtoLens.defMessage) "ListTasksRequest"
  buildMessage
    = \ _x
        -> Data.ProtoLens.Encoding.Wire.buildFieldSet
             (Lens.Family2.view Data.ProtoLens.unknownFields _x)
instance Control.DeepSeq.NFData ListTasksRequest where
  rnf
    = \ x__
        -> Control.DeepSeq.deepseq
             (_ListTasksRequest'_unknownFields x__) ()
{- | Fields :
     
         * 'Proto.Taskboard.V1.Task_Fields.tasks' @:: Lens' ListTasksResponse [Task]@
         * 'Proto.Taskboard.V1.Task_Fields.vec'tasks' @:: Lens' ListTasksResponse (Data.Vector.Vector Task)@ -}
data ListTasksResponse
  = ListTasksResponse'_constructor {_ListTasksResponse'tasks :: !(Data.Vector.Vector Task),
                                    _ListTasksResponse'_unknownFields :: !Data.ProtoLens.FieldSet}
  deriving stock (Prelude.Eq, Prelude.Ord)
instance Prelude.Show ListTasksResponse where
  showsPrec _ __x __s
    = Prelude.showChar
        '{'
        (Prelude.showString
           (Data.ProtoLens.showMessageShort __x) (Prelude.showChar '}' __s))
instance Data.ProtoLens.Field.HasField ListTasksResponse "tasks" [Task] where
  fieldOf _
    = (Prelude..)
        (Lens.Family2.Unchecked.lens
           _ListTasksResponse'tasks
           (\ x__ y__ -> x__ {_ListTasksResponse'tasks = y__}))
        (Lens.Family2.Unchecked.lens
           Data.Vector.Generic.toList
           (\ _ y__ -> Data.Vector.Generic.fromList y__))
instance Data.ProtoLens.Field.HasField ListTasksResponse "vec'tasks" (Data.Vector.Vector Task) where
  fieldOf _
    = (Prelude..)
        (Lens.Family2.Unchecked.lens
           _ListTasksResponse'tasks
           (\ x__ y__ -> x__ {_ListTasksResponse'tasks = y__}))
        Prelude.id
instance Data.ProtoLens.Message ListTasksResponse where
  messageName _ = Data.Text.pack "taskboard.v1.ListTasksResponse"
  packedMessageDescriptor _
    = "\n\
      \\DC1ListTasksResponse\DC2(\n\
      \\ENQtasks\CAN\SOH \ETX(\v2\DC2.taskboard.v1.TaskR\ENQtasks"
  packedFileDescriptor _ = packedFileDescriptor
  fieldsByTag
    = let
        tasks__field_descriptor
          = Data.ProtoLens.FieldDescriptor
              "tasks"
              (Data.ProtoLens.MessageField Data.ProtoLens.MessageType ::
                 Data.ProtoLens.FieldTypeDescriptor Task)
              (Data.ProtoLens.RepeatedField
                 Data.ProtoLens.Unpacked (Data.ProtoLens.Field.field @"tasks")) ::
              Data.ProtoLens.FieldDescriptor ListTasksResponse
      in
        Data.Map.fromList [(Data.ProtoLens.Tag 1, tasks__field_descriptor)]
  unknownFields
    = Lens.Family2.Unchecked.lens
        _ListTasksResponse'_unknownFields
        (\ x__ y__ -> x__ {_ListTasksResponse'_unknownFields = y__})
  defMessage
    = ListTasksResponse'_constructor
        {_ListTasksResponse'tasks = Data.Vector.Generic.empty,
         _ListTasksResponse'_unknownFields = []}
  parseMessage
    = let
        loop ::
          ListTasksResponse
          -> Data.ProtoLens.Encoding.Growing.Growing Data.Vector.Vector Data.ProtoLens.Encoding.Growing.RealWorld Task
             -> Data.ProtoLens.Encoding.Bytes.Parser ListTasksResponse
        loop x mutable'tasks
          = do end <- Data.ProtoLens.Encoding.Bytes.atEnd
               if end then
                   do frozen'tasks <- Data.ProtoLens.Encoding.Parser.Unsafe.unsafeLiftIO
                                        (Data.ProtoLens.Encoding.Growing.unsafeFreeze mutable'tasks)
                      (let missing = []
                       in
                         if Prelude.null missing then
                             Prelude.return ()
                         else
                             Prelude.fail
                               ((Prelude.++)
                                  "Missing required fields: "
                                  (Prelude.show (missing :: [Prelude.String]))))
                      Prelude.return
                        (Lens.Family2.over
                           Data.ProtoLens.unknownFields (\ !t -> Prelude.reverse t)
                           (Lens.Family2.set
                              (Data.ProtoLens.Field.field @"vec'tasks") frozen'tasks x))
               else
                   do tag <- Data.ProtoLens.Encoding.Bytes.getVarInt
                      case tag of
                        10
                          -> do !y <- (Data.ProtoLens.Encoding.Bytes.<?>)
                                        (do len <- Data.ProtoLens.Encoding.Bytes.getVarInt
                                            Data.ProtoLens.Encoding.Bytes.isolate
                                              (Prelude.fromIntegral len)
                                              Data.ProtoLens.parseMessage)
                                        "tasks"
                                v <- Data.ProtoLens.Encoding.Parser.Unsafe.unsafeLiftIO
                                       (Data.ProtoLens.Encoding.Growing.append mutable'tasks y)
                                loop x v
                        wire
                          -> do !y <- Data.ProtoLens.Encoding.Wire.parseTaggedValueFromWire
                                        wire
                                loop
                                  (Lens.Family2.over
                                     Data.ProtoLens.unknownFields (\ !t -> (:) y t) x)
                                  mutable'tasks
      in
        (Data.ProtoLens.Encoding.Bytes.<?>)
          (do mutable'tasks <- Data.ProtoLens.Encoding.Parser.Unsafe.unsafeLiftIO
                                 Data.ProtoLens.Encoding.Growing.new
              loop Data.ProtoLens.defMessage mutable'tasks)
          "ListTasksResponse"
  buildMessage
    = \ _x
        -> (Data.Monoid.<>)
             (Data.ProtoLens.Encoding.Bytes.foldMapBuilder
                (\ _v
                   -> (Data.Monoid.<>)
                        (Data.ProtoLens.Encoding.Bytes.putVarInt 10)
                        ((Prelude..)
                           (\ bs
                              -> (Data.Monoid.<>)
                                   (Data.ProtoLens.Encoding.Bytes.putVarInt
                                      (Prelude.fromIntegral (Data.ByteString.length bs)))
                                   (Data.ProtoLens.Encoding.Bytes.putBytes bs))
                           Data.ProtoLens.encodeMessage _v))
                (Lens.Family2.view (Data.ProtoLens.Field.field @"vec'tasks") _x))
             (Data.ProtoLens.Encoding.Wire.buildFieldSet
                (Lens.Family2.view Data.ProtoLens.unknownFields _x))
instance Control.DeepSeq.NFData ListTasksResponse where
  rnf
    = \ x__
        -> Control.DeepSeq.deepseq
             (_ListTasksResponse'_unknownFields x__)
             (Control.DeepSeq.deepseq (_ListTasksResponse'tasks x__) ())
{- | Fields :
      -}
data SignOutRequest
  = SignOutRequest'_constructor {_SignOutRequest'_unknownFields :: !Data.ProtoLens.FieldSet}
  deriving stock (Prelude.Eq, Prelude.Ord)
instance Prelude.Show SignOutRequest where
  showsPrec _ __x __s
    = Prelude.showChar
        '{'
        (Prelude.showString
           (Data.ProtoLens.showMessageShort __x) (Prelude.showChar '}' __s))
instance Data.ProtoLens.Message SignOutRequest where
  messageName _ = Data.Text.pack "taskboard.v1.SignOutRequest"
  packedMessageDescriptor _
    = "\n\
      \\SOSignOutRequest"
  packedFileDescriptor _ = packedFileDescriptor
  fieldsByTag = let in Data.Map.fromList []
  unknownFields
    = Lens.Family2.Unchecked.lens
        _SignOutRequest'_unknownFields
        (\ x__ y__ -> x__ {_SignOutRequest'_unknownFields = y__})
  defMessage
    = SignOutRequest'_constructor {_SignOutRequest'_unknownFields = []}
  parseMessage
    = let
        loop ::
          SignOutRequest
          -> Data.ProtoLens.Encoding.Bytes.Parser SignOutRequest
        loop x
          = do end <- Data.ProtoLens.Encoding.Bytes.atEnd
               if end then
                   do (let missing = []
                       in
                         if Prelude.null missing then
                             Prelude.return ()
                         else
                             Prelude.fail
                               ((Prelude.++)
                                  "Missing required fields: "
                                  (Prelude.show (missing :: [Prelude.String]))))
                      Prelude.return
                        (Lens.Family2.over
                           Data.ProtoLens.unknownFields (\ !t -> Prelude.reverse t) x)
               else
                   do tag <- Data.ProtoLens.Encoding.Bytes.getVarInt
                      case tag of
                        wire
                          -> do !y <- Data.ProtoLens.Encoding.Wire.parseTaggedValueFromWire
                                        wire
                                loop
                                  (Lens.Family2.over
                                     Data.ProtoLens.unknownFields (\ !t -> (:) y t) x)
      in
        (Data.ProtoLens.Encoding.Bytes.<?>)
          (do loop Data.ProtoLens.defMessage) "SignOutRequest"
  buildMessage
    = \ _x
        -> Data.ProtoLens.Encoding.Wire.buildFieldSet
             (Lens.Family2.view Data.ProtoLens.unknownFields _x)
instance Control.DeepSeq.NFData SignOutRequest where
  rnf
    = \ x__
        -> Control.DeepSeq.deepseq (_SignOutRequest'_unknownFields x__) ()
{- | Fields :
      -}
data SignOutResponse
  = SignOutResponse'_constructor {_SignOutResponse'_unknownFields :: !Data.ProtoLens.FieldSet}
  deriving stock (Prelude.Eq, Prelude.Ord)
instance Prelude.Show SignOutResponse where
  showsPrec _ __x __s
    = Prelude.showChar
        '{'
        (Prelude.showString
           (Data.ProtoLens.showMessageShort __x) (Prelude.showChar '}' __s))
instance Data.ProtoLens.Message SignOutResponse where
  messageName _ = Data.Text.pack "taskboard.v1.SignOutResponse"
  packedMessageDescriptor _
    = "\n\
      \\SISignOutResponse"
  packedFileDescriptor _ = packedFileDescriptor
  fieldsByTag = let in Data.Map.fromList []
  unknownFields
    = Lens.Family2.Unchecked.lens
        _SignOutResponse'_unknownFields
        (\ x__ y__ -> x__ {_SignOutResponse'_unknownFields = y__})
  defMessage
    = SignOutResponse'_constructor
        {_SignOutResponse'_unknownFields = []}
  parseMessage
    = let
        loop ::
          SignOutResponse
          -> Data.ProtoLens.Encoding.Bytes.Parser SignOutResponse
        loop x
          = do end <- Data.ProtoLens.Encoding.Bytes.atEnd
               if end then
                   do (let missing = []
                       in
                         if Prelude.null missing then
                             Prelude.return ()
                         else
                             Prelude.fail
                               ((Prelude.++)
                                  "Missing required fields: "
                                  (Prelude.show (missing :: [Prelude.String]))))
                      Prelude.return
                        (Lens.Family2.over
                           Data.ProtoLens.unknownFields (\ !t -> Prelude.reverse t) x)
               else
                   do tag <- Data.ProtoLens.Encoding.Bytes.getVarInt
                      case tag of
                        wire
                          -> do !y <- Data.ProtoLens.Encoding.Wire.parseTaggedValueFromWire
                                        wire
                                loop
                                  (Lens.Family2.over
                                     Data.ProtoLens.unknownFields (\ !t -> (:) y t) x)
      in
        (Data.ProtoLens.Encoding.Bytes.<?>)
          (do loop Data.ProtoLens.defMessage) "SignOutResponse"
  buildMessage
    = \ _x
        -> Data.ProtoLens.Encoding.Wire.buildFieldSet
             (Lens.Family2.view Data.ProtoLens.unknownFields _x)
instance Control.DeepSeq.NFData SignOutResponse where
  rnf
    = \ x__
        -> Control.DeepSeq.deepseq (_SignOutResponse'_unknownFields x__) ()
{- | Fields :
     
         * 'Proto.Taskboard.V1.Task_Fields.id' @:: Lens' Task Data.Text.Text@
         * 'Proto.Taskboard.V1.Task_Fields.title' @:: Lens' Task Data.Text.Text@
         * 'Proto.Taskboard.V1.Task_Fields.status' @:: Lens' Task TaskStatus@
         * 'Proto.Taskboard.V1.Task_Fields.createdBy' @:: Lens' Task Data.Text.Text@
         * 'Proto.Taskboard.V1.Task_Fields.createdAt' @:: Lens' Task Proto.Google.Protobuf.Timestamp.Timestamp@
         * 'Proto.Taskboard.V1.Task_Fields.maybe'createdAt' @:: Lens' Task (Prelude.Maybe Proto.Google.Protobuf.Timestamp.Timestamp)@
         * 'Proto.Taskboard.V1.Task_Fields.updatedAt' @:: Lens' Task Proto.Google.Protobuf.Timestamp.Timestamp@
         * 'Proto.Taskboard.V1.Task_Fields.maybe'updatedAt' @:: Lens' Task (Prelude.Maybe Proto.Google.Protobuf.Timestamp.Timestamp)@
         * 'Proto.Taskboard.V1.Task_Fields.version' @:: Lens' Task Data.Word.Word32@ -}
data Task
  = Task'_constructor {_Task'id :: !Data.Text.Text,
                       _Task'title :: !Data.Text.Text,
                       _Task'status :: !TaskStatus,
                       _Task'createdBy :: !Data.Text.Text,
                       _Task'createdAt :: !(Prelude.Maybe Proto.Google.Protobuf.Timestamp.Timestamp),
                       _Task'updatedAt :: !(Prelude.Maybe Proto.Google.Protobuf.Timestamp.Timestamp),
                       _Task'version :: !Data.Word.Word32,
                       _Task'_unknownFields :: !Data.ProtoLens.FieldSet}
  deriving stock (Prelude.Eq, Prelude.Ord)
instance Prelude.Show Task where
  showsPrec _ __x __s
    = Prelude.showChar
        '{'
        (Prelude.showString
           (Data.ProtoLens.showMessageShort __x) (Prelude.showChar '}' __s))
instance Data.ProtoLens.Field.HasField Task "id" Data.Text.Text where
  fieldOf _
    = (Prelude..)
        (Lens.Family2.Unchecked.lens
           _Task'id (\ x__ y__ -> x__ {_Task'id = y__}))
        Prelude.id
instance Data.ProtoLens.Field.HasField Task "title" Data.Text.Text where
  fieldOf _
    = (Prelude..)
        (Lens.Family2.Unchecked.lens
           _Task'title (\ x__ y__ -> x__ {_Task'title = y__}))
        Prelude.id
instance Data.ProtoLens.Field.HasField Task "status" TaskStatus where
  fieldOf _
    = (Prelude..)
        (Lens.Family2.Unchecked.lens
           _Task'status (\ x__ y__ -> x__ {_Task'status = y__}))
        Prelude.id
instance Data.ProtoLens.Field.HasField Task "createdBy" Data.Text.Text where
  fieldOf _
    = (Prelude..)
        (Lens.Family2.Unchecked.lens
           _Task'createdBy (\ x__ y__ -> x__ {_Task'createdBy = y__}))
        Prelude.id
instance Data.ProtoLens.Field.HasField Task "createdAt" Proto.Google.Protobuf.Timestamp.Timestamp where
  fieldOf _
    = (Prelude..)
        (Lens.Family2.Unchecked.lens
           _Task'createdAt (\ x__ y__ -> x__ {_Task'createdAt = y__}))
        (Data.ProtoLens.maybeLens Data.ProtoLens.defMessage)
instance Data.ProtoLens.Field.HasField Task "maybe'createdAt" (Prelude.Maybe Proto.Google.Protobuf.Timestamp.Timestamp) where
  fieldOf _
    = (Prelude..)
        (Lens.Family2.Unchecked.lens
           _Task'createdAt (\ x__ y__ -> x__ {_Task'createdAt = y__}))
        Prelude.id
instance Data.ProtoLens.Field.HasField Task "updatedAt" Proto.Google.Protobuf.Timestamp.Timestamp where
  fieldOf _
    = (Prelude..)
        (Lens.Family2.Unchecked.lens
           _Task'updatedAt (\ x__ y__ -> x__ {_Task'updatedAt = y__}))
        (Data.ProtoLens.maybeLens Data.ProtoLens.defMessage)
instance Data.ProtoLens.Field.HasField Task "maybe'updatedAt" (Prelude.Maybe Proto.Google.Protobuf.Timestamp.Timestamp) where
  fieldOf _
    = (Prelude..)
        (Lens.Family2.Unchecked.lens
           _Task'updatedAt (\ x__ y__ -> x__ {_Task'updatedAt = y__}))
        Prelude.id
instance Data.ProtoLens.Field.HasField Task "version" Data.Word.Word32 where
  fieldOf _
    = (Prelude..)
        (Lens.Family2.Unchecked.lens
           _Task'version (\ x__ y__ -> x__ {_Task'version = y__}))
        Prelude.id
instance Data.ProtoLens.Message Task where
  messageName _ = Data.Text.pack "taskboard.v1.Task"
  packedMessageDescriptor _
    = "\n\
      \\EOTTask\DC2\SO\n\
      \\STXid\CAN\SOH \SOH(\tR\STXid\DC2\DC4\n\
      \\ENQtitle\CAN\STX \SOH(\tR\ENQtitle\DC20\n\
      \\ACKstatus\CAN\ETX \SOH(\SO2\CAN.taskboard.v1.TaskStatusR\ACKstatus\DC2\GS\n\
      \\n\
      \created_by\CAN\EOT \SOH(\tR\tcreatedBy\DC29\n\
      \\n\
      \created_at\CAN\ENQ \SOH(\v2\SUB.google.protobuf.TimestampR\tcreatedAt\DC29\n\
      \\n\
      \updated_at\CAN\ACK \SOH(\v2\SUB.google.protobuf.TimestampR\tupdatedAt\DC2\CAN\n\
      \\aversion\CAN\a \SOH(\rR\aversion"
  packedFileDescriptor _ = packedFileDescriptor
  fieldsByTag
    = let
        id__field_descriptor
          = Data.ProtoLens.FieldDescriptor
              "id"
              (Data.ProtoLens.ScalarField Data.ProtoLens.StringField ::
                 Data.ProtoLens.FieldTypeDescriptor Data.Text.Text)
              (Data.ProtoLens.PlainField
                 Data.ProtoLens.Optional (Data.ProtoLens.Field.field @"id")) ::
              Data.ProtoLens.FieldDescriptor Task
        title__field_descriptor
          = Data.ProtoLens.FieldDescriptor
              "title"
              (Data.ProtoLens.ScalarField Data.ProtoLens.StringField ::
                 Data.ProtoLens.FieldTypeDescriptor Data.Text.Text)
              (Data.ProtoLens.PlainField
                 Data.ProtoLens.Optional (Data.ProtoLens.Field.field @"title")) ::
              Data.ProtoLens.FieldDescriptor Task
        status__field_descriptor
          = Data.ProtoLens.FieldDescriptor
              "status"
              (Data.ProtoLens.ScalarField Data.ProtoLens.EnumField ::
                 Data.ProtoLens.FieldTypeDescriptor TaskStatus)
              (Data.ProtoLens.PlainField
                 Data.ProtoLens.Optional (Data.ProtoLens.Field.field @"status")) ::
              Data.ProtoLens.FieldDescriptor Task
        createdBy__field_descriptor
          = Data.ProtoLens.FieldDescriptor
              "created_by"
              (Data.ProtoLens.ScalarField Data.ProtoLens.StringField ::
                 Data.ProtoLens.FieldTypeDescriptor Data.Text.Text)
              (Data.ProtoLens.PlainField
                 Data.ProtoLens.Optional
                 (Data.ProtoLens.Field.field @"createdBy")) ::
              Data.ProtoLens.FieldDescriptor Task
        createdAt__field_descriptor
          = Data.ProtoLens.FieldDescriptor
              "created_at"
              (Data.ProtoLens.MessageField Data.ProtoLens.MessageType ::
                 Data.ProtoLens.FieldTypeDescriptor Proto.Google.Protobuf.Timestamp.Timestamp)
              (Data.ProtoLens.OptionalField
                 (Data.ProtoLens.Field.field @"maybe'createdAt")) ::
              Data.ProtoLens.FieldDescriptor Task
        updatedAt__field_descriptor
          = Data.ProtoLens.FieldDescriptor
              "updated_at"
              (Data.ProtoLens.MessageField Data.ProtoLens.MessageType ::
                 Data.ProtoLens.FieldTypeDescriptor Proto.Google.Protobuf.Timestamp.Timestamp)
              (Data.ProtoLens.OptionalField
                 (Data.ProtoLens.Field.field @"maybe'updatedAt")) ::
              Data.ProtoLens.FieldDescriptor Task
        version__field_descriptor
          = Data.ProtoLens.FieldDescriptor
              "version"
              (Data.ProtoLens.ScalarField Data.ProtoLens.UInt32Field ::
                 Data.ProtoLens.FieldTypeDescriptor Data.Word.Word32)
              (Data.ProtoLens.PlainField
                 Data.ProtoLens.Optional (Data.ProtoLens.Field.field @"version")) ::
              Data.ProtoLens.FieldDescriptor Task
      in
        Data.Map.fromList
          [(Data.ProtoLens.Tag 1, id__field_descriptor),
           (Data.ProtoLens.Tag 2, title__field_descriptor),
           (Data.ProtoLens.Tag 3, status__field_descriptor),
           (Data.ProtoLens.Tag 4, createdBy__field_descriptor),
           (Data.ProtoLens.Tag 5, createdAt__field_descriptor),
           (Data.ProtoLens.Tag 6, updatedAt__field_descriptor),
           (Data.ProtoLens.Tag 7, version__field_descriptor)]
  unknownFields
    = Lens.Family2.Unchecked.lens
        _Task'_unknownFields
        (\ x__ y__ -> x__ {_Task'_unknownFields = y__})
  defMessage
    = Task'_constructor
        {_Task'id = Data.ProtoLens.fieldDefault,
         _Task'title = Data.ProtoLens.fieldDefault,
         _Task'status = Data.ProtoLens.fieldDefault,
         _Task'createdBy = Data.ProtoLens.fieldDefault,
         _Task'createdAt = Prelude.Nothing,
         _Task'updatedAt = Prelude.Nothing,
         _Task'version = Data.ProtoLens.fieldDefault,
         _Task'_unknownFields = []}
  parseMessage
    = let
        loop :: Task -> Data.ProtoLens.Encoding.Bytes.Parser Task
        loop x
          = do end <- Data.ProtoLens.Encoding.Bytes.atEnd
               if end then
                   do (let missing = []
                       in
                         if Prelude.null missing then
                             Prelude.return ()
                         else
                             Prelude.fail
                               ((Prelude.++)
                                  "Missing required fields: "
                                  (Prelude.show (missing :: [Prelude.String]))))
                      Prelude.return
                        (Lens.Family2.over
                           Data.ProtoLens.unknownFields (\ !t -> Prelude.reverse t) x)
               else
                   do tag <- Data.ProtoLens.Encoding.Bytes.getVarInt
                      case tag of
                        10
                          -> do y <- (Data.ProtoLens.Encoding.Bytes.<?>)
                                       (do len <- Data.ProtoLens.Encoding.Bytes.getVarInt
                                           Data.ProtoLens.Encoding.Bytes.getText
                                             (Prelude.fromIntegral len))
                                       "id"
                                loop (Lens.Family2.set (Data.ProtoLens.Field.field @"id") y x)
                        18
                          -> do y <- (Data.ProtoLens.Encoding.Bytes.<?>)
                                       (do len <- Data.ProtoLens.Encoding.Bytes.getVarInt
                                           Data.ProtoLens.Encoding.Bytes.getText
                                             (Prelude.fromIntegral len))
                                       "title"
                                loop (Lens.Family2.set (Data.ProtoLens.Field.field @"title") y x)
                        24
                          -> do y <- (Data.ProtoLens.Encoding.Bytes.<?>)
                                       (Prelude.fmap
                                          Prelude.toEnum
                                          (Prelude.fmap
                                             Prelude.fromIntegral
                                             Data.ProtoLens.Encoding.Bytes.getVarInt))
                                       "status"
                                loop (Lens.Family2.set (Data.ProtoLens.Field.field @"status") y x)
                        34
                          -> do y <- (Data.ProtoLens.Encoding.Bytes.<?>)
                                       (do len <- Data.ProtoLens.Encoding.Bytes.getVarInt
                                           Data.ProtoLens.Encoding.Bytes.getText
                                             (Prelude.fromIntegral len))
                                       "created_by"
                                loop
                                  (Lens.Family2.set (Data.ProtoLens.Field.field @"createdBy") y x)
                        42
                          -> do y <- (Data.ProtoLens.Encoding.Bytes.<?>)
                                       (do len <- Data.ProtoLens.Encoding.Bytes.getVarInt
                                           Data.ProtoLens.Encoding.Bytes.isolate
                                             (Prelude.fromIntegral len) Data.ProtoLens.parseMessage)
                                       "created_at"
                                loop
                                  (Lens.Family2.set (Data.ProtoLens.Field.field @"createdAt") y x)
                        50
                          -> do y <- (Data.ProtoLens.Encoding.Bytes.<?>)
                                       (do len <- Data.ProtoLens.Encoding.Bytes.getVarInt
                                           Data.ProtoLens.Encoding.Bytes.isolate
                                             (Prelude.fromIntegral len) Data.ProtoLens.parseMessage)
                                       "updated_at"
                                loop
                                  (Lens.Family2.set (Data.ProtoLens.Field.field @"updatedAt") y x)
                        56
                          -> do y <- (Data.ProtoLens.Encoding.Bytes.<?>)
                                       (Prelude.fmap
                                          Prelude.fromIntegral
                                          Data.ProtoLens.Encoding.Bytes.getVarInt)
                                       "version"
                                loop (Lens.Family2.set (Data.ProtoLens.Field.field @"version") y x)
                        wire
                          -> do !y <- Data.ProtoLens.Encoding.Wire.parseTaggedValueFromWire
                                        wire
                                loop
                                  (Lens.Family2.over
                                     Data.ProtoLens.unknownFields (\ !t -> (:) y t) x)
      in
        (Data.ProtoLens.Encoding.Bytes.<?>)
          (do loop Data.ProtoLens.defMessage) "Task"
  buildMessage
    = \ _x
        -> (Data.Monoid.<>)
             (let _v = Lens.Family2.view (Data.ProtoLens.Field.field @"id") _x
              in
                if (Prelude.==) _v Data.ProtoLens.fieldDefault then
                    Data.Monoid.mempty
                else
                    (Data.Monoid.<>)
                      (Data.ProtoLens.Encoding.Bytes.putVarInt 10)
                      ((Prelude..)
                         (\ bs
                            -> (Data.Monoid.<>)
                                 (Data.ProtoLens.Encoding.Bytes.putVarInt
                                    (Prelude.fromIntegral (Data.ByteString.length bs)))
                                 (Data.ProtoLens.Encoding.Bytes.putBytes bs))
                         Data.Text.Encoding.encodeUtf8 _v))
             ((Data.Monoid.<>)
                (let
                   _v = Lens.Family2.view (Data.ProtoLens.Field.field @"title") _x
                 in
                   if (Prelude.==) _v Data.ProtoLens.fieldDefault then
                       Data.Monoid.mempty
                   else
                       (Data.Monoid.<>)
                         (Data.ProtoLens.Encoding.Bytes.putVarInt 18)
                         ((Prelude..)
                            (\ bs
                               -> (Data.Monoid.<>)
                                    (Data.ProtoLens.Encoding.Bytes.putVarInt
                                       (Prelude.fromIntegral (Data.ByteString.length bs)))
                                    (Data.ProtoLens.Encoding.Bytes.putBytes bs))
                            Data.Text.Encoding.encodeUtf8 _v))
                ((Data.Monoid.<>)
                   (let
                      _v = Lens.Family2.view (Data.ProtoLens.Field.field @"status") _x
                    in
                      if (Prelude.==) _v Data.ProtoLens.fieldDefault then
                          Data.Monoid.mempty
                      else
                          (Data.Monoid.<>)
                            (Data.ProtoLens.Encoding.Bytes.putVarInt 24)
                            ((Prelude..)
                               ((Prelude..)
                                  Data.ProtoLens.Encoding.Bytes.putVarInt Prelude.fromIntegral)
                               Prelude.fromEnum _v))
                   ((Data.Monoid.<>)
                      (let
                         _v = Lens.Family2.view (Data.ProtoLens.Field.field @"createdBy") _x
                       in
                         if (Prelude.==) _v Data.ProtoLens.fieldDefault then
                             Data.Monoid.mempty
                         else
                             (Data.Monoid.<>)
                               (Data.ProtoLens.Encoding.Bytes.putVarInt 34)
                               ((Prelude..)
                                  (\ bs
                                     -> (Data.Monoid.<>)
                                          (Data.ProtoLens.Encoding.Bytes.putVarInt
                                             (Prelude.fromIntegral (Data.ByteString.length bs)))
                                          (Data.ProtoLens.Encoding.Bytes.putBytes bs))
                                  Data.Text.Encoding.encodeUtf8 _v))
                      ((Data.Monoid.<>)
                         (case
                              Lens.Family2.view
                                (Data.ProtoLens.Field.field @"maybe'createdAt") _x
                          of
                            Prelude.Nothing -> Data.Monoid.mempty
                            (Prelude.Just _v)
                              -> (Data.Monoid.<>)
                                   (Data.ProtoLens.Encoding.Bytes.putVarInt 42)
                                   ((Prelude..)
                                      (\ bs
                                         -> (Data.Monoid.<>)
                                              (Data.ProtoLens.Encoding.Bytes.putVarInt
                                                 (Prelude.fromIntegral (Data.ByteString.length bs)))
                                              (Data.ProtoLens.Encoding.Bytes.putBytes bs))
                                      Data.ProtoLens.encodeMessage _v))
                         ((Data.Monoid.<>)
                            (case
                                 Lens.Family2.view
                                   (Data.ProtoLens.Field.field @"maybe'updatedAt") _x
                             of
                               Prelude.Nothing -> Data.Monoid.mempty
                               (Prelude.Just _v)
                                 -> (Data.Monoid.<>)
                                      (Data.ProtoLens.Encoding.Bytes.putVarInt 50)
                                      ((Prelude..)
                                         (\ bs
                                            -> (Data.Monoid.<>)
                                                 (Data.ProtoLens.Encoding.Bytes.putVarInt
                                                    (Prelude.fromIntegral
                                                       (Data.ByteString.length bs)))
                                                 (Data.ProtoLens.Encoding.Bytes.putBytes bs))
                                         Data.ProtoLens.encodeMessage _v))
                            ((Data.Monoid.<>)
                               (let
                                  _v = Lens.Family2.view (Data.ProtoLens.Field.field @"version") _x
                                in
                                  if (Prelude.==) _v Data.ProtoLens.fieldDefault then
                                      Data.Monoid.mempty
                                  else
                                      (Data.Monoid.<>)
                                        (Data.ProtoLens.Encoding.Bytes.putVarInt 56)
                                        ((Prelude..)
                                           Data.ProtoLens.Encoding.Bytes.putVarInt
                                           Prelude.fromIntegral _v))
                               (Data.ProtoLens.Encoding.Wire.buildFieldSet
                                  (Lens.Family2.view Data.ProtoLens.unknownFields _x))))))))
instance Control.DeepSeq.NFData Task where
  rnf
    = \ x__
        -> Control.DeepSeq.deepseq
             (_Task'_unknownFields x__)
             (Control.DeepSeq.deepseq
                (_Task'id x__)
                (Control.DeepSeq.deepseq
                   (_Task'title x__)
                   (Control.DeepSeq.deepseq
                      (_Task'status x__)
                      (Control.DeepSeq.deepseq
                         (_Task'createdBy x__)
                         (Control.DeepSeq.deepseq
                            (_Task'createdAt x__)
                            (Control.DeepSeq.deepseq
                               (_Task'updatedAt x__)
                               (Control.DeepSeq.deepseq (_Task'version x__) ())))))))
{- | Fields :
     
         * 'Proto.Taskboard.V1.Task_Fields.tasks' @:: Lens' TaskSnapshot [Task]@
         * 'Proto.Taskboard.V1.Task_Fields.vec'tasks' @:: Lens' TaskSnapshot (Data.Vector.Vector Task)@ -}
data TaskSnapshot
  = TaskSnapshot'_constructor {_TaskSnapshot'tasks :: !(Data.Vector.Vector Task),
                               _TaskSnapshot'_unknownFields :: !Data.ProtoLens.FieldSet}
  deriving stock (Prelude.Eq, Prelude.Ord)
instance Prelude.Show TaskSnapshot where
  showsPrec _ __x __s
    = Prelude.showChar
        '{'
        (Prelude.showString
           (Data.ProtoLens.showMessageShort __x) (Prelude.showChar '}' __s))
instance Data.ProtoLens.Field.HasField TaskSnapshot "tasks" [Task] where
  fieldOf _
    = (Prelude..)
        (Lens.Family2.Unchecked.lens
           _TaskSnapshot'tasks (\ x__ y__ -> x__ {_TaskSnapshot'tasks = y__}))
        (Lens.Family2.Unchecked.lens
           Data.Vector.Generic.toList
           (\ _ y__ -> Data.Vector.Generic.fromList y__))
instance Data.ProtoLens.Field.HasField TaskSnapshot "vec'tasks" (Data.Vector.Vector Task) where
  fieldOf _
    = (Prelude..)
        (Lens.Family2.Unchecked.lens
           _TaskSnapshot'tasks (\ x__ y__ -> x__ {_TaskSnapshot'tasks = y__}))
        Prelude.id
instance Data.ProtoLens.Message TaskSnapshot where
  messageName _ = Data.Text.pack "taskboard.v1.TaskSnapshot"
  packedMessageDescriptor _
    = "\n\
      \\fTaskSnapshot\DC2(\n\
      \\ENQtasks\CAN\SOH \ETX(\v2\DC2.taskboard.v1.TaskR\ENQtasks"
  packedFileDescriptor _ = packedFileDescriptor
  fieldsByTag
    = let
        tasks__field_descriptor
          = Data.ProtoLens.FieldDescriptor
              "tasks"
              (Data.ProtoLens.MessageField Data.ProtoLens.MessageType ::
                 Data.ProtoLens.FieldTypeDescriptor Task)
              (Data.ProtoLens.RepeatedField
                 Data.ProtoLens.Unpacked (Data.ProtoLens.Field.field @"tasks")) ::
              Data.ProtoLens.FieldDescriptor TaskSnapshot
      in
        Data.Map.fromList [(Data.ProtoLens.Tag 1, tasks__field_descriptor)]
  unknownFields
    = Lens.Family2.Unchecked.lens
        _TaskSnapshot'_unknownFields
        (\ x__ y__ -> x__ {_TaskSnapshot'_unknownFields = y__})
  defMessage
    = TaskSnapshot'_constructor
        {_TaskSnapshot'tasks = Data.Vector.Generic.empty,
         _TaskSnapshot'_unknownFields = []}
  parseMessage
    = let
        loop ::
          TaskSnapshot
          -> Data.ProtoLens.Encoding.Growing.Growing Data.Vector.Vector Data.ProtoLens.Encoding.Growing.RealWorld Task
             -> Data.ProtoLens.Encoding.Bytes.Parser TaskSnapshot
        loop x mutable'tasks
          = do end <- Data.ProtoLens.Encoding.Bytes.atEnd
               if end then
                   do frozen'tasks <- Data.ProtoLens.Encoding.Parser.Unsafe.unsafeLiftIO
                                        (Data.ProtoLens.Encoding.Growing.unsafeFreeze mutable'tasks)
                      (let missing = []
                       in
                         if Prelude.null missing then
                             Prelude.return ()
                         else
                             Prelude.fail
                               ((Prelude.++)
                                  "Missing required fields: "
                                  (Prelude.show (missing :: [Prelude.String]))))
                      Prelude.return
                        (Lens.Family2.over
                           Data.ProtoLens.unknownFields (\ !t -> Prelude.reverse t)
                           (Lens.Family2.set
                              (Data.ProtoLens.Field.field @"vec'tasks") frozen'tasks x))
               else
                   do tag <- Data.ProtoLens.Encoding.Bytes.getVarInt
                      case tag of
                        10
                          -> do !y <- (Data.ProtoLens.Encoding.Bytes.<?>)
                                        (do len <- Data.ProtoLens.Encoding.Bytes.getVarInt
                                            Data.ProtoLens.Encoding.Bytes.isolate
                                              (Prelude.fromIntegral len)
                                              Data.ProtoLens.parseMessage)
                                        "tasks"
                                v <- Data.ProtoLens.Encoding.Parser.Unsafe.unsafeLiftIO
                                       (Data.ProtoLens.Encoding.Growing.append mutable'tasks y)
                                loop x v
                        wire
                          -> do !y <- Data.ProtoLens.Encoding.Wire.parseTaggedValueFromWire
                                        wire
                                loop
                                  (Lens.Family2.over
                                     Data.ProtoLens.unknownFields (\ !t -> (:) y t) x)
                                  mutable'tasks
      in
        (Data.ProtoLens.Encoding.Bytes.<?>)
          (do mutable'tasks <- Data.ProtoLens.Encoding.Parser.Unsafe.unsafeLiftIO
                                 Data.ProtoLens.Encoding.Growing.new
              loop Data.ProtoLens.defMessage mutable'tasks)
          "TaskSnapshot"
  buildMessage
    = \ _x
        -> (Data.Monoid.<>)
             (Data.ProtoLens.Encoding.Bytes.foldMapBuilder
                (\ _v
                   -> (Data.Monoid.<>)
                        (Data.ProtoLens.Encoding.Bytes.putVarInt 10)
                        ((Prelude..)
                           (\ bs
                              -> (Data.Monoid.<>)
                                   (Data.ProtoLens.Encoding.Bytes.putVarInt
                                      (Prelude.fromIntegral (Data.ByteString.length bs)))
                                   (Data.ProtoLens.Encoding.Bytes.putBytes bs))
                           Data.ProtoLens.encodeMessage _v))
                (Lens.Family2.view (Data.ProtoLens.Field.field @"vec'tasks") _x))
             (Data.ProtoLens.Encoding.Wire.buildFieldSet
                (Lens.Family2.view Data.ProtoLens.unknownFields _x))
instance Control.DeepSeq.NFData TaskSnapshot where
  rnf
    = \ x__
        -> Control.DeepSeq.deepseq
             (_TaskSnapshot'_unknownFields x__)
             (Control.DeepSeq.deepseq (_TaskSnapshot'tasks x__) ())
newtype TaskStatus'UnrecognizedValue
  = TaskStatus'UnrecognizedValue Data.Int.Int32
  deriving stock (Prelude.Eq, Prelude.Ord, Prelude.Show)
data TaskStatus
  = TASK_STATUS_UNSPECIFIED |
    TASK_STATUS_TODO |
    TASK_STATUS_DOING |
    TASK_STATUS_DONE |
    TaskStatus'Unrecognized !TaskStatus'UnrecognizedValue
  deriving stock (Prelude.Show, Prelude.Eq, Prelude.Ord)
instance Data.ProtoLens.MessageEnum TaskStatus where
  maybeToEnum 0 = Prelude.Just TASK_STATUS_UNSPECIFIED
  maybeToEnum 1 = Prelude.Just TASK_STATUS_TODO
  maybeToEnum 2 = Prelude.Just TASK_STATUS_DOING
  maybeToEnum 3 = Prelude.Just TASK_STATUS_DONE
  maybeToEnum k
    = Prelude.Just
        (TaskStatus'Unrecognized
           (TaskStatus'UnrecognizedValue (Prelude.fromIntegral k)))
  showEnum TASK_STATUS_UNSPECIFIED = "TASK_STATUS_UNSPECIFIED"
  showEnum TASK_STATUS_TODO = "TASK_STATUS_TODO"
  showEnum TASK_STATUS_DOING = "TASK_STATUS_DOING"
  showEnum TASK_STATUS_DONE = "TASK_STATUS_DONE"
  showEnum (TaskStatus'Unrecognized (TaskStatus'UnrecognizedValue k))
    = Prelude.show k
  readEnum k
    | (Prelude.==) k "TASK_STATUS_UNSPECIFIED"
    = Prelude.Just TASK_STATUS_UNSPECIFIED
    | (Prelude.==) k "TASK_STATUS_TODO" = Prelude.Just TASK_STATUS_TODO
    | (Prelude.==) k "TASK_STATUS_DOING"
    = Prelude.Just TASK_STATUS_DOING
    | (Prelude.==) k "TASK_STATUS_DONE" = Prelude.Just TASK_STATUS_DONE
    | Prelude.otherwise
    = (Prelude.>>=) (Text.Read.readMaybe k) Data.ProtoLens.maybeToEnum
instance Prelude.Bounded TaskStatus where
  minBound = TASK_STATUS_UNSPECIFIED
  maxBound = TASK_STATUS_DONE
instance Prelude.Enum TaskStatus where
  toEnum k__
    = Prelude.maybe
        (Prelude.error
           ((Prelude.++)
              "toEnum: unknown value for enum TaskStatus: " (Prelude.show k__)))
        Prelude.id (Data.ProtoLens.maybeToEnum k__)
  fromEnum TASK_STATUS_UNSPECIFIED = 0
  fromEnum TASK_STATUS_TODO = 1
  fromEnum TASK_STATUS_DOING = 2
  fromEnum TASK_STATUS_DONE = 3
  fromEnum (TaskStatus'Unrecognized (TaskStatus'UnrecognizedValue k))
    = Prelude.fromIntegral k
  succ TASK_STATUS_DONE
    = Prelude.error
        "TaskStatus.succ: bad argument TASK_STATUS_DONE. This value would be out of bounds."
  succ TASK_STATUS_UNSPECIFIED = TASK_STATUS_TODO
  succ TASK_STATUS_TODO = TASK_STATUS_DOING
  succ TASK_STATUS_DOING = TASK_STATUS_DONE
  succ (TaskStatus'Unrecognized _)
    = Prelude.error "TaskStatus.succ: bad argument: unrecognized value"
  pred TASK_STATUS_UNSPECIFIED
    = Prelude.error
        "TaskStatus.pred: bad argument TASK_STATUS_UNSPECIFIED. This value would be out of bounds."
  pred TASK_STATUS_TODO = TASK_STATUS_UNSPECIFIED
  pred TASK_STATUS_DOING = TASK_STATUS_TODO
  pred TASK_STATUS_DONE = TASK_STATUS_DOING
  pred (TaskStatus'Unrecognized _)
    = Prelude.error "TaskStatus.pred: bad argument: unrecognized value"
  enumFrom = Data.ProtoLens.Message.Enum.messageEnumFrom
  enumFromTo = Data.ProtoLens.Message.Enum.messageEnumFromTo
  enumFromThen = Data.ProtoLens.Message.Enum.messageEnumFromThen
  enumFromThenTo = Data.ProtoLens.Message.Enum.messageEnumFromThenTo
instance Data.ProtoLens.FieldDefault TaskStatus where
  fieldDefault = TASK_STATUS_UNSPECIFIED
instance Control.DeepSeq.NFData TaskStatus where
  rnf x__ = Prelude.seq x__ ()
{- | Fields :
      -}
data WatchTasksRequest
  = WatchTasksRequest'_constructor {_WatchTasksRequest'_unknownFields :: !Data.ProtoLens.FieldSet}
  deriving stock (Prelude.Eq, Prelude.Ord)
instance Prelude.Show WatchTasksRequest where
  showsPrec _ __x __s
    = Prelude.showChar
        '{'
        (Prelude.showString
           (Data.ProtoLens.showMessageShort __x) (Prelude.showChar '}' __s))
instance Data.ProtoLens.Message WatchTasksRequest where
  messageName _ = Data.Text.pack "taskboard.v1.WatchTasksRequest"
  packedMessageDescriptor _
    = "\n\
      \\DC1WatchTasksRequest"
  packedFileDescriptor _ = packedFileDescriptor
  fieldsByTag = let in Data.Map.fromList []
  unknownFields
    = Lens.Family2.Unchecked.lens
        _WatchTasksRequest'_unknownFields
        (\ x__ y__ -> x__ {_WatchTasksRequest'_unknownFields = y__})
  defMessage
    = WatchTasksRequest'_constructor
        {_WatchTasksRequest'_unknownFields = []}
  parseMessage
    = let
        loop ::
          WatchTasksRequest
          -> Data.ProtoLens.Encoding.Bytes.Parser WatchTasksRequest
        loop x
          = do end <- Data.ProtoLens.Encoding.Bytes.atEnd
               if end then
                   do (let missing = []
                       in
                         if Prelude.null missing then
                             Prelude.return ()
                         else
                             Prelude.fail
                               ((Prelude.++)
                                  "Missing required fields: "
                                  (Prelude.show (missing :: [Prelude.String]))))
                      Prelude.return
                        (Lens.Family2.over
                           Data.ProtoLens.unknownFields (\ !t -> Prelude.reverse t) x)
               else
                   do tag <- Data.ProtoLens.Encoding.Bytes.getVarInt
                      case tag of
                        wire
                          -> do !y <- Data.ProtoLens.Encoding.Wire.parseTaggedValueFromWire
                                        wire
                                loop
                                  (Lens.Family2.over
                                     Data.ProtoLens.unknownFields (\ !t -> (:) y t) x)
      in
        (Data.ProtoLens.Encoding.Bytes.<?>)
          (do loop Data.ProtoLens.defMessage) "WatchTasksRequest"
  buildMessage
    = \ _x
        -> Data.ProtoLens.Encoding.Wire.buildFieldSet
             (Lens.Family2.view Data.ProtoLens.unknownFields _x)
instance Control.DeepSeq.NFData WatchTasksRequest where
  rnf
    = \ x__
        -> Control.DeepSeq.deepseq
             (_WatchTasksRequest'_unknownFields x__) ()
{- | Fields :
     
         * 'Proto.Taskboard.V1.Task_Fields.maybe'event' @:: Lens' WatchTasksResponse (Prelude.Maybe WatchTasksResponse'Event)@
         * 'Proto.Taskboard.V1.Task_Fields.maybe'snapshot' @:: Lens' WatchTasksResponse (Prelude.Maybe TaskSnapshot)@
         * 'Proto.Taskboard.V1.Task_Fields.snapshot' @:: Lens' WatchTasksResponse TaskSnapshot@
         * 'Proto.Taskboard.V1.Task_Fields.maybe'created' @:: Lens' WatchTasksResponse (Prelude.Maybe Task)@
         * 'Proto.Taskboard.V1.Task_Fields.created' @:: Lens' WatchTasksResponse Task@
         * 'Proto.Taskboard.V1.Task_Fields.maybe'updated' @:: Lens' WatchTasksResponse (Prelude.Maybe Task)@
         * 'Proto.Taskboard.V1.Task_Fields.updated' @:: Lens' WatchTasksResponse Task@
         * 'Proto.Taskboard.V1.Task_Fields.maybe'deletedId' @:: Lens' WatchTasksResponse (Prelude.Maybe Data.Text.Text)@
         * 'Proto.Taskboard.V1.Task_Fields.deletedId' @:: Lens' WatchTasksResponse Data.Text.Text@ -}
data WatchTasksResponse
  = WatchTasksResponse'_constructor {_WatchTasksResponse'event :: !(Prelude.Maybe WatchTasksResponse'Event),
                                     _WatchTasksResponse'_unknownFields :: !Data.ProtoLens.FieldSet}
  deriving stock (Prelude.Eq, Prelude.Ord)
instance Prelude.Show WatchTasksResponse where
  showsPrec _ __x __s
    = Prelude.showChar
        '{'
        (Prelude.showString
           (Data.ProtoLens.showMessageShort __x) (Prelude.showChar '}' __s))
data WatchTasksResponse'Event
  = WatchTasksResponse'Snapshot !TaskSnapshot |
    WatchTasksResponse'Created !Task |
    WatchTasksResponse'Updated !Task |
    WatchTasksResponse'DeletedId !Data.Text.Text
  deriving stock (Prelude.Show, Prelude.Eq, Prelude.Ord)
instance Data.ProtoLens.Field.HasField WatchTasksResponse "maybe'event" (Prelude.Maybe WatchTasksResponse'Event) where
  fieldOf _
    = (Prelude..)
        (Lens.Family2.Unchecked.lens
           _WatchTasksResponse'event
           (\ x__ y__ -> x__ {_WatchTasksResponse'event = y__}))
        Prelude.id
instance Data.ProtoLens.Field.HasField WatchTasksResponse "maybe'snapshot" (Prelude.Maybe TaskSnapshot) where
  fieldOf _
    = (Prelude..)
        (Lens.Family2.Unchecked.lens
           _WatchTasksResponse'event
           (\ x__ y__ -> x__ {_WatchTasksResponse'event = y__}))
        (Lens.Family2.Unchecked.lens
           (\ x__
              -> case x__ of
                   (Prelude.Just (WatchTasksResponse'Snapshot x__val))
                     -> Prelude.Just x__val
                   _otherwise -> Prelude.Nothing)
           (\ _ y__ -> Prelude.fmap WatchTasksResponse'Snapshot y__))
instance Data.ProtoLens.Field.HasField WatchTasksResponse "snapshot" TaskSnapshot where
  fieldOf _
    = (Prelude..)
        (Lens.Family2.Unchecked.lens
           _WatchTasksResponse'event
           (\ x__ y__ -> x__ {_WatchTasksResponse'event = y__}))
        ((Prelude..)
           (Lens.Family2.Unchecked.lens
              (\ x__
                 -> case x__ of
                      (Prelude.Just (WatchTasksResponse'Snapshot x__val))
                        -> Prelude.Just x__val
                      _otherwise -> Prelude.Nothing)
              (\ _ y__ -> Prelude.fmap WatchTasksResponse'Snapshot y__))
           (Data.ProtoLens.maybeLens Data.ProtoLens.defMessage))
instance Data.ProtoLens.Field.HasField WatchTasksResponse "maybe'created" (Prelude.Maybe Task) where
  fieldOf _
    = (Prelude..)
        (Lens.Family2.Unchecked.lens
           _WatchTasksResponse'event
           (\ x__ y__ -> x__ {_WatchTasksResponse'event = y__}))
        (Lens.Family2.Unchecked.lens
           (\ x__
              -> case x__ of
                   (Prelude.Just (WatchTasksResponse'Created x__val))
                     -> Prelude.Just x__val
                   _otherwise -> Prelude.Nothing)
           (\ _ y__ -> Prelude.fmap WatchTasksResponse'Created y__))
instance Data.ProtoLens.Field.HasField WatchTasksResponse "created" Task where
  fieldOf _
    = (Prelude..)
        (Lens.Family2.Unchecked.lens
           _WatchTasksResponse'event
           (\ x__ y__ -> x__ {_WatchTasksResponse'event = y__}))
        ((Prelude..)
           (Lens.Family2.Unchecked.lens
              (\ x__
                 -> case x__ of
                      (Prelude.Just (WatchTasksResponse'Created x__val))
                        -> Prelude.Just x__val
                      _otherwise -> Prelude.Nothing)
              (\ _ y__ -> Prelude.fmap WatchTasksResponse'Created y__))
           (Data.ProtoLens.maybeLens Data.ProtoLens.defMessage))
instance Data.ProtoLens.Field.HasField WatchTasksResponse "maybe'updated" (Prelude.Maybe Task) where
  fieldOf _
    = (Prelude..)
        (Lens.Family2.Unchecked.lens
           _WatchTasksResponse'event
           (\ x__ y__ -> x__ {_WatchTasksResponse'event = y__}))
        (Lens.Family2.Unchecked.lens
           (\ x__
              -> case x__ of
                   (Prelude.Just (WatchTasksResponse'Updated x__val))
                     -> Prelude.Just x__val
                   _otherwise -> Prelude.Nothing)
           (\ _ y__ -> Prelude.fmap WatchTasksResponse'Updated y__))
instance Data.ProtoLens.Field.HasField WatchTasksResponse "updated" Task where
  fieldOf _
    = (Prelude..)
        (Lens.Family2.Unchecked.lens
           _WatchTasksResponse'event
           (\ x__ y__ -> x__ {_WatchTasksResponse'event = y__}))
        ((Prelude..)
           (Lens.Family2.Unchecked.lens
              (\ x__
                 -> case x__ of
                      (Prelude.Just (WatchTasksResponse'Updated x__val))
                        -> Prelude.Just x__val
                      _otherwise -> Prelude.Nothing)
              (\ _ y__ -> Prelude.fmap WatchTasksResponse'Updated y__))
           (Data.ProtoLens.maybeLens Data.ProtoLens.defMessage))
instance Data.ProtoLens.Field.HasField WatchTasksResponse "maybe'deletedId" (Prelude.Maybe Data.Text.Text) where
  fieldOf _
    = (Prelude..)
        (Lens.Family2.Unchecked.lens
           _WatchTasksResponse'event
           (\ x__ y__ -> x__ {_WatchTasksResponse'event = y__}))
        (Lens.Family2.Unchecked.lens
           (\ x__
              -> case x__ of
                   (Prelude.Just (WatchTasksResponse'DeletedId x__val))
                     -> Prelude.Just x__val
                   _otherwise -> Prelude.Nothing)
           (\ _ y__ -> Prelude.fmap WatchTasksResponse'DeletedId y__))
instance Data.ProtoLens.Field.HasField WatchTasksResponse "deletedId" Data.Text.Text where
  fieldOf _
    = (Prelude..)
        (Lens.Family2.Unchecked.lens
           _WatchTasksResponse'event
           (\ x__ y__ -> x__ {_WatchTasksResponse'event = y__}))
        ((Prelude..)
           (Lens.Family2.Unchecked.lens
              (\ x__
                 -> case x__ of
                      (Prelude.Just (WatchTasksResponse'DeletedId x__val))
                        -> Prelude.Just x__val
                      _otherwise -> Prelude.Nothing)
              (\ _ y__ -> Prelude.fmap WatchTasksResponse'DeletedId y__))
           (Data.ProtoLens.maybeLens Data.ProtoLens.fieldDefault))
instance Data.ProtoLens.Message WatchTasksResponse where
  messageName _ = Data.Text.pack "taskboard.v1.WatchTasksResponse"
  packedMessageDescriptor _
    = "\n\
      \\DC2WatchTasksResponse\DC28\n\
      \\bsnapshot\CAN\SOH \SOH(\v2\SUB.taskboard.v1.TaskSnapshotH\NULR\bsnapshot\DC2.\n\
      \\acreated\CAN\STX \SOH(\v2\DC2.taskboard.v1.TaskH\NULR\acreated\DC2.\n\
      \\aupdated\CAN\ETX \SOH(\v2\DC2.taskboard.v1.TaskH\NULR\aupdated\DC2\US\n\
      \\n\
      \deleted_id\CAN\EOT \SOH(\tH\NULR\tdeletedIdB\a\n\
      \\ENQevent"
  packedFileDescriptor _ = packedFileDescriptor
  fieldsByTag
    = let
        snapshot__field_descriptor
          = Data.ProtoLens.FieldDescriptor
              "snapshot"
              (Data.ProtoLens.MessageField Data.ProtoLens.MessageType ::
                 Data.ProtoLens.FieldTypeDescriptor TaskSnapshot)
              (Data.ProtoLens.OptionalField
                 (Data.ProtoLens.Field.field @"maybe'snapshot")) ::
              Data.ProtoLens.FieldDescriptor WatchTasksResponse
        created__field_descriptor
          = Data.ProtoLens.FieldDescriptor
              "created"
              (Data.ProtoLens.MessageField Data.ProtoLens.MessageType ::
                 Data.ProtoLens.FieldTypeDescriptor Task)
              (Data.ProtoLens.OptionalField
                 (Data.ProtoLens.Field.field @"maybe'created")) ::
              Data.ProtoLens.FieldDescriptor WatchTasksResponse
        updated__field_descriptor
          = Data.ProtoLens.FieldDescriptor
              "updated"
              (Data.ProtoLens.MessageField Data.ProtoLens.MessageType ::
                 Data.ProtoLens.FieldTypeDescriptor Task)
              (Data.ProtoLens.OptionalField
                 (Data.ProtoLens.Field.field @"maybe'updated")) ::
              Data.ProtoLens.FieldDescriptor WatchTasksResponse
        deletedId__field_descriptor
          = Data.ProtoLens.FieldDescriptor
              "deleted_id"
              (Data.ProtoLens.ScalarField Data.ProtoLens.StringField ::
                 Data.ProtoLens.FieldTypeDescriptor Data.Text.Text)
              (Data.ProtoLens.OptionalField
                 (Data.ProtoLens.Field.field @"maybe'deletedId")) ::
              Data.ProtoLens.FieldDescriptor WatchTasksResponse
      in
        Data.Map.fromList
          [(Data.ProtoLens.Tag 1, snapshot__field_descriptor),
           (Data.ProtoLens.Tag 2, created__field_descriptor),
           (Data.ProtoLens.Tag 3, updated__field_descriptor),
           (Data.ProtoLens.Tag 4, deletedId__field_descriptor)]
  unknownFields
    = Lens.Family2.Unchecked.lens
        _WatchTasksResponse'_unknownFields
        (\ x__ y__ -> x__ {_WatchTasksResponse'_unknownFields = y__})
  defMessage
    = WatchTasksResponse'_constructor
        {_WatchTasksResponse'event = Prelude.Nothing,
         _WatchTasksResponse'_unknownFields = []}
  parseMessage
    = let
        loop ::
          WatchTasksResponse
          -> Data.ProtoLens.Encoding.Bytes.Parser WatchTasksResponse
        loop x
          = do end <- Data.ProtoLens.Encoding.Bytes.atEnd
               if end then
                   do (let missing = []
                       in
                         if Prelude.null missing then
                             Prelude.return ()
                         else
                             Prelude.fail
                               ((Prelude.++)
                                  "Missing required fields: "
                                  (Prelude.show (missing :: [Prelude.String]))))
                      Prelude.return
                        (Lens.Family2.over
                           Data.ProtoLens.unknownFields (\ !t -> Prelude.reverse t) x)
               else
                   do tag <- Data.ProtoLens.Encoding.Bytes.getVarInt
                      case tag of
                        10
                          -> do y <- (Data.ProtoLens.Encoding.Bytes.<?>)
                                       (do len <- Data.ProtoLens.Encoding.Bytes.getVarInt
                                           Data.ProtoLens.Encoding.Bytes.isolate
                                             (Prelude.fromIntegral len) Data.ProtoLens.parseMessage)
                                       "snapshot"
                                loop
                                  (Lens.Family2.set (Data.ProtoLens.Field.field @"snapshot") y x)
                        18
                          -> do y <- (Data.ProtoLens.Encoding.Bytes.<?>)
                                       (do len <- Data.ProtoLens.Encoding.Bytes.getVarInt
                                           Data.ProtoLens.Encoding.Bytes.isolate
                                             (Prelude.fromIntegral len) Data.ProtoLens.parseMessage)
                                       "created"
                                loop (Lens.Family2.set (Data.ProtoLens.Field.field @"created") y x)
                        26
                          -> do y <- (Data.ProtoLens.Encoding.Bytes.<?>)
                                       (do len <- Data.ProtoLens.Encoding.Bytes.getVarInt
                                           Data.ProtoLens.Encoding.Bytes.isolate
                                             (Prelude.fromIntegral len) Data.ProtoLens.parseMessage)
                                       "updated"
                                loop (Lens.Family2.set (Data.ProtoLens.Field.field @"updated") y x)
                        34
                          -> do y <- (Data.ProtoLens.Encoding.Bytes.<?>)
                                       (do len <- Data.ProtoLens.Encoding.Bytes.getVarInt
                                           Data.ProtoLens.Encoding.Bytes.getText
                                             (Prelude.fromIntegral len))
                                       "deleted_id"
                                loop
                                  (Lens.Family2.set (Data.ProtoLens.Field.field @"deletedId") y x)
                        wire
                          -> do !y <- Data.ProtoLens.Encoding.Wire.parseTaggedValueFromWire
                                        wire
                                loop
                                  (Lens.Family2.over
                                     Data.ProtoLens.unknownFields (\ !t -> (:) y t) x)
      in
        (Data.ProtoLens.Encoding.Bytes.<?>)
          (do loop Data.ProtoLens.defMessage) "WatchTasksResponse"
  buildMessage
    = \ _x
        -> (Data.Monoid.<>)
             (case
                  Lens.Family2.view (Data.ProtoLens.Field.field @"maybe'event") _x
              of
                Prelude.Nothing -> Data.Monoid.mempty
                (Prelude.Just (WatchTasksResponse'Snapshot v))
                  -> (Data.Monoid.<>)
                       (Data.ProtoLens.Encoding.Bytes.putVarInt 10)
                       ((Prelude..)
                          (\ bs
                             -> (Data.Monoid.<>)
                                  (Data.ProtoLens.Encoding.Bytes.putVarInt
                                     (Prelude.fromIntegral (Data.ByteString.length bs)))
                                  (Data.ProtoLens.Encoding.Bytes.putBytes bs))
                          Data.ProtoLens.encodeMessage v)
                (Prelude.Just (WatchTasksResponse'Created v))
                  -> (Data.Monoid.<>)
                       (Data.ProtoLens.Encoding.Bytes.putVarInt 18)
                       ((Prelude..)
                          (\ bs
                             -> (Data.Monoid.<>)
                                  (Data.ProtoLens.Encoding.Bytes.putVarInt
                                     (Prelude.fromIntegral (Data.ByteString.length bs)))
                                  (Data.ProtoLens.Encoding.Bytes.putBytes bs))
                          Data.ProtoLens.encodeMessage v)
                (Prelude.Just (WatchTasksResponse'Updated v))
                  -> (Data.Monoid.<>)
                       (Data.ProtoLens.Encoding.Bytes.putVarInt 26)
                       ((Prelude..)
                          (\ bs
                             -> (Data.Monoid.<>)
                                  (Data.ProtoLens.Encoding.Bytes.putVarInt
                                     (Prelude.fromIntegral (Data.ByteString.length bs)))
                                  (Data.ProtoLens.Encoding.Bytes.putBytes bs))
                          Data.ProtoLens.encodeMessage v)
                (Prelude.Just (WatchTasksResponse'DeletedId v))
                  -> (Data.Monoid.<>)
                       (Data.ProtoLens.Encoding.Bytes.putVarInt 34)
                       ((Prelude..)
                          (\ bs
                             -> (Data.Monoid.<>)
                                  (Data.ProtoLens.Encoding.Bytes.putVarInt
                                     (Prelude.fromIntegral (Data.ByteString.length bs)))
                                  (Data.ProtoLens.Encoding.Bytes.putBytes bs))
                          Data.Text.Encoding.encodeUtf8 v))
             (Data.ProtoLens.Encoding.Wire.buildFieldSet
                (Lens.Family2.view Data.ProtoLens.unknownFields _x))
instance Control.DeepSeq.NFData WatchTasksResponse where
  rnf
    = \ x__
        -> Control.DeepSeq.deepseq
             (_WatchTasksResponse'_unknownFields x__)
             (Control.DeepSeq.deepseq (_WatchTasksResponse'event x__) ())
instance Control.DeepSeq.NFData WatchTasksResponse'Event where
  rnf (WatchTasksResponse'Snapshot x__) = Control.DeepSeq.rnf x__
  rnf (WatchTasksResponse'Created x__) = Control.DeepSeq.rnf x__
  rnf (WatchTasksResponse'Updated x__) = Control.DeepSeq.rnf x__
  rnf (WatchTasksResponse'DeletedId x__) = Control.DeepSeq.rnf x__
_WatchTasksResponse'Snapshot ::
  Data.ProtoLens.Prism.Prism' WatchTasksResponse'Event TaskSnapshot
_WatchTasksResponse'Snapshot
  = Data.ProtoLens.Prism.prism'
      WatchTasksResponse'Snapshot
      (\ p__
         -> case p__ of
              (WatchTasksResponse'Snapshot p__val) -> Prelude.Just p__val
              _otherwise -> Prelude.Nothing)
_WatchTasksResponse'Created ::
  Data.ProtoLens.Prism.Prism' WatchTasksResponse'Event Task
_WatchTasksResponse'Created
  = Data.ProtoLens.Prism.prism'
      WatchTasksResponse'Created
      (\ p__
         -> case p__ of
              (WatchTasksResponse'Created p__val) -> Prelude.Just p__val
              _otherwise -> Prelude.Nothing)
_WatchTasksResponse'Updated ::
  Data.ProtoLens.Prism.Prism' WatchTasksResponse'Event Task
_WatchTasksResponse'Updated
  = Data.ProtoLens.Prism.prism'
      WatchTasksResponse'Updated
      (\ p__
         -> case p__ of
              (WatchTasksResponse'Updated p__val) -> Prelude.Just p__val
              _otherwise -> Prelude.Nothing)
_WatchTasksResponse'DeletedId ::
  Data.ProtoLens.Prism.Prism' WatchTasksResponse'Event Data.Text.Text
_WatchTasksResponse'DeletedId
  = Data.ProtoLens.Prism.prism'
      WatchTasksResponse'DeletedId
      (\ p__
         -> case p__ of
              (WatchTasksResponse'DeletedId p__val) -> Prelude.Just p__val
              _otherwise -> Prelude.Nothing)
{- | Fields :
      -}
data WhoAmIRequest
  = WhoAmIRequest'_constructor {_WhoAmIRequest'_unknownFields :: !Data.ProtoLens.FieldSet}
  deriving stock (Prelude.Eq, Prelude.Ord)
instance Prelude.Show WhoAmIRequest where
  showsPrec _ __x __s
    = Prelude.showChar
        '{'
        (Prelude.showString
           (Data.ProtoLens.showMessageShort __x) (Prelude.showChar '}' __s))
instance Data.ProtoLens.Message WhoAmIRequest where
  messageName _ = Data.Text.pack "taskboard.v1.WhoAmIRequest"
  packedMessageDescriptor _
    = "\n\
      \\rWhoAmIRequest"
  packedFileDescriptor _ = packedFileDescriptor
  fieldsByTag = let in Data.Map.fromList []
  unknownFields
    = Lens.Family2.Unchecked.lens
        _WhoAmIRequest'_unknownFields
        (\ x__ y__ -> x__ {_WhoAmIRequest'_unknownFields = y__})
  defMessage
    = WhoAmIRequest'_constructor {_WhoAmIRequest'_unknownFields = []}
  parseMessage
    = let
        loop ::
          WhoAmIRequest -> Data.ProtoLens.Encoding.Bytes.Parser WhoAmIRequest
        loop x
          = do end <- Data.ProtoLens.Encoding.Bytes.atEnd
               if end then
                   do (let missing = []
                       in
                         if Prelude.null missing then
                             Prelude.return ()
                         else
                             Prelude.fail
                               ((Prelude.++)
                                  "Missing required fields: "
                                  (Prelude.show (missing :: [Prelude.String]))))
                      Prelude.return
                        (Lens.Family2.over
                           Data.ProtoLens.unknownFields (\ !t -> Prelude.reverse t) x)
               else
                   do tag <- Data.ProtoLens.Encoding.Bytes.getVarInt
                      case tag of
                        wire
                          -> do !y <- Data.ProtoLens.Encoding.Wire.parseTaggedValueFromWire
                                        wire
                                loop
                                  (Lens.Family2.over
                                     Data.ProtoLens.unknownFields (\ !t -> (:) y t) x)
      in
        (Data.ProtoLens.Encoding.Bytes.<?>)
          (do loop Data.ProtoLens.defMessage) "WhoAmIRequest"
  buildMessage
    = \ _x
        -> Data.ProtoLens.Encoding.Wire.buildFieldSet
             (Lens.Family2.view Data.ProtoLens.unknownFields _x)
instance Control.DeepSeq.NFData WhoAmIRequest where
  rnf
    = \ x__
        -> Control.DeepSeq.deepseq (_WhoAmIRequest'_unknownFields x__) ()
{- | Fields :
     
         * 'Proto.Taskboard.V1.Task_Fields.commonName' @:: Lens' WhoAmIResponse Data.Text.Text@
         * 'Proto.Taskboard.V1.Task_Fields.transport' @:: Lens' WhoAmIResponse Data.Text.Text@
         * 'Proto.Taskboard.V1.Task_Fields.hasSession' @:: Lens' WhoAmIResponse Prelude.Bool@ -}
data WhoAmIResponse
  = WhoAmIResponse'_constructor {_WhoAmIResponse'commonName :: !Data.Text.Text,
                                 _WhoAmIResponse'transport :: !Data.Text.Text,
                                 _WhoAmIResponse'hasSession :: !Prelude.Bool,
                                 _WhoAmIResponse'_unknownFields :: !Data.ProtoLens.FieldSet}
  deriving stock (Prelude.Eq, Prelude.Ord)
instance Prelude.Show WhoAmIResponse where
  showsPrec _ __x __s
    = Prelude.showChar
        '{'
        (Prelude.showString
           (Data.ProtoLens.showMessageShort __x) (Prelude.showChar '}' __s))
instance Data.ProtoLens.Field.HasField WhoAmIResponse "commonName" Data.Text.Text where
  fieldOf _
    = (Prelude..)
        (Lens.Family2.Unchecked.lens
           _WhoAmIResponse'commonName
           (\ x__ y__ -> x__ {_WhoAmIResponse'commonName = y__}))
        Prelude.id
instance Data.ProtoLens.Field.HasField WhoAmIResponse "transport" Data.Text.Text where
  fieldOf _
    = (Prelude..)
        (Lens.Family2.Unchecked.lens
           _WhoAmIResponse'transport
           (\ x__ y__ -> x__ {_WhoAmIResponse'transport = y__}))
        Prelude.id
instance Data.ProtoLens.Field.HasField WhoAmIResponse "hasSession" Prelude.Bool where
  fieldOf _
    = (Prelude..)
        (Lens.Family2.Unchecked.lens
           _WhoAmIResponse'hasSession
           (\ x__ y__ -> x__ {_WhoAmIResponse'hasSession = y__}))
        Prelude.id
instance Data.ProtoLens.Message WhoAmIResponse where
  messageName _ = Data.Text.pack "taskboard.v1.WhoAmIResponse"
  packedMessageDescriptor _
    = "\n\
      \\SOWhoAmIResponse\DC2\US\n\
      \\vcommon_name\CAN\SOH \SOH(\tR\n\
      \commonName\DC2\FS\n\
      \\ttransport\CAN\STX \SOH(\tR\ttransport\DC2\US\n\
      \\vhas_session\CAN\ETX \SOH(\bR\n\
      \hasSession"
  packedFileDescriptor _ = packedFileDescriptor
  fieldsByTag
    = let
        commonName__field_descriptor
          = Data.ProtoLens.FieldDescriptor
              "common_name"
              (Data.ProtoLens.ScalarField Data.ProtoLens.StringField ::
                 Data.ProtoLens.FieldTypeDescriptor Data.Text.Text)
              (Data.ProtoLens.PlainField
                 Data.ProtoLens.Optional
                 (Data.ProtoLens.Field.field @"commonName")) ::
              Data.ProtoLens.FieldDescriptor WhoAmIResponse
        transport__field_descriptor
          = Data.ProtoLens.FieldDescriptor
              "transport"
              (Data.ProtoLens.ScalarField Data.ProtoLens.StringField ::
                 Data.ProtoLens.FieldTypeDescriptor Data.Text.Text)
              (Data.ProtoLens.PlainField
                 Data.ProtoLens.Optional
                 (Data.ProtoLens.Field.field @"transport")) ::
              Data.ProtoLens.FieldDescriptor WhoAmIResponse
        hasSession__field_descriptor
          = Data.ProtoLens.FieldDescriptor
              "has_session"
              (Data.ProtoLens.ScalarField Data.ProtoLens.BoolField ::
                 Data.ProtoLens.FieldTypeDescriptor Prelude.Bool)
              (Data.ProtoLens.PlainField
                 Data.ProtoLens.Optional
                 (Data.ProtoLens.Field.field @"hasSession")) ::
              Data.ProtoLens.FieldDescriptor WhoAmIResponse
      in
        Data.Map.fromList
          [(Data.ProtoLens.Tag 1, commonName__field_descriptor),
           (Data.ProtoLens.Tag 2, transport__field_descriptor),
           (Data.ProtoLens.Tag 3, hasSession__field_descriptor)]
  unknownFields
    = Lens.Family2.Unchecked.lens
        _WhoAmIResponse'_unknownFields
        (\ x__ y__ -> x__ {_WhoAmIResponse'_unknownFields = y__})
  defMessage
    = WhoAmIResponse'_constructor
        {_WhoAmIResponse'commonName = Data.ProtoLens.fieldDefault,
         _WhoAmIResponse'transport = Data.ProtoLens.fieldDefault,
         _WhoAmIResponse'hasSession = Data.ProtoLens.fieldDefault,
         _WhoAmIResponse'_unknownFields = []}
  parseMessage
    = let
        loop ::
          WhoAmIResponse
          -> Data.ProtoLens.Encoding.Bytes.Parser WhoAmIResponse
        loop x
          = do end <- Data.ProtoLens.Encoding.Bytes.atEnd
               if end then
                   do (let missing = []
                       in
                         if Prelude.null missing then
                             Prelude.return ()
                         else
                             Prelude.fail
                               ((Prelude.++)
                                  "Missing required fields: "
                                  (Prelude.show (missing :: [Prelude.String]))))
                      Prelude.return
                        (Lens.Family2.over
                           Data.ProtoLens.unknownFields (\ !t -> Prelude.reverse t) x)
               else
                   do tag <- Data.ProtoLens.Encoding.Bytes.getVarInt
                      case tag of
                        10
                          -> do y <- (Data.ProtoLens.Encoding.Bytes.<?>)
                                       (do len <- Data.ProtoLens.Encoding.Bytes.getVarInt
                                           Data.ProtoLens.Encoding.Bytes.getText
                                             (Prelude.fromIntegral len))
                                       "common_name"
                                loop
                                  (Lens.Family2.set (Data.ProtoLens.Field.field @"commonName") y x)
                        18
                          -> do y <- (Data.ProtoLens.Encoding.Bytes.<?>)
                                       (do len <- Data.ProtoLens.Encoding.Bytes.getVarInt
                                           Data.ProtoLens.Encoding.Bytes.getText
                                             (Prelude.fromIntegral len))
                                       "transport"
                                loop
                                  (Lens.Family2.set (Data.ProtoLens.Field.field @"transport") y x)
                        24
                          -> do y <- (Data.ProtoLens.Encoding.Bytes.<?>)
                                       (Prelude.fmap
                                          ((Prelude./=) 0) Data.ProtoLens.Encoding.Bytes.getVarInt)
                                       "has_session"
                                loop
                                  (Lens.Family2.set (Data.ProtoLens.Field.field @"hasSession") y x)
                        wire
                          -> do !y <- Data.ProtoLens.Encoding.Wire.parseTaggedValueFromWire
                                        wire
                                loop
                                  (Lens.Family2.over
                                     Data.ProtoLens.unknownFields (\ !t -> (:) y t) x)
      in
        (Data.ProtoLens.Encoding.Bytes.<?>)
          (do loop Data.ProtoLens.defMessage) "WhoAmIResponse"
  buildMessage
    = \ _x
        -> (Data.Monoid.<>)
             (let
                _v
                  = Lens.Family2.view (Data.ProtoLens.Field.field @"commonName") _x
              in
                if (Prelude.==) _v Data.ProtoLens.fieldDefault then
                    Data.Monoid.mempty
                else
                    (Data.Monoid.<>)
                      (Data.ProtoLens.Encoding.Bytes.putVarInt 10)
                      ((Prelude..)
                         (\ bs
                            -> (Data.Monoid.<>)
                                 (Data.ProtoLens.Encoding.Bytes.putVarInt
                                    (Prelude.fromIntegral (Data.ByteString.length bs)))
                                 (Data.ProtoLens.Encoding.Bytes.putBytes bs))
                         Data.Text.Encoding.encodeUtf8 _v))
             ((Data.Monoid.<>)
                (let
                   _v = Lens.Family2.view (Data.ProtoLens.Field.field @"transport") _x
                 in
                   if (Prelude.==) _v Data.ProtoLens.fieldDefault then
                       Data.Monoid.mempty
                   else
                       (Data.Monoid.<>)
                         (Data.ProtoLens.Encoding.Bytes.putVarInt 18)
                         ((Prelude..)
                            (\ bs
                               -> (Data.Monoid.<>)
                                    (Data.ProtoLens.Encoding.Bytes.putVarInt
                                       (Prelude.fromIntegral (Data.ByteString.length bs)))
                                    (Data.ProtoLens.Encoding.Bytes.putBytes bs))
                            Data.Text.Encoding.encodeUtf8 _v))
                ((Data.Monoid.<>)
                   (let
                      _v
                        = Lens.Family2.view (Data.ProtoLens.Field.field @"hasSession") _x
                    in
                      if (Prelude.==) _v Data.ProtoLens.fieldDefault then
                          Data.Monoid.mempty
                      else
                          (Data.Monoid.<>)
                            (Data.ProtoLens.Encoding.Bytes.putVarInt 24)
                            ((Prelude..)
                               Data.ProtoLens.Encoding.Bytes.putVarInt (\ b -> if b then 1 else 0)
                               _v))
                   (Data.ProtoLens.Encoding.Wire.buildFieldSet
                      (Lens.Family2.view Data.ProtoLens.unknownFields _x))))
instance Control.DeepSeq.NFData WhoAmIResponse where
  rnf
    = \ x__
        -> Control.DeepSeq.deepseq
             (_WhoAmIResponse'_unknownFields x__)
             (Control.DeepSeq.deepseq
                (_WhoAmIResponse'commonName x__)
                (Control.DeepSeq.deepseq
                   (_WhoAmIResponse'transport x__)
                   (Control.DeepSeq.deepseq (_WhoAmIResponse'hasSession x__) ())))
data TaskService = TaskService {}
instance Data.ProtoLens.Service.Types.Service TaskService where
  type ServiceName TaskService = "TaskService"
  type ServicePackage TaskService = "taskboard.v1"
  type ServiceMethods TaskService = '["changeTaskStatus",
                                      "createTask",
                                      "deleteTask",
                                      "listTasks",
                                      "signOut",
                                      "watchTasks",
                                      "whoAmI"]
  packedServiceDescriptor _
    = "\n\
      \\vTaskService\DC2O\n\
      \\n\
      \CreateTask\DC2\US.taskboard.v1.CreateTaskRequest\SUB .taskboard.v1.CreateTaskResponse\DC2L\n\
      \\tListTasks\DC2\RS.taskboard.v1.ListTasksRequest\SUB\US.taskboard.v1.ListTasksResponse\DC2a\n\
      \\DLEChangeTaskStatus\DC2%.taskboard.v1.ChangeTaskStatusRequest\SUB&.taskboard.v1.ChangeTaskStatusResponse\DC2O\n\
      \\n\
      \DeleteTask\DC2\US.taskboard.v1.DeleteTaskRequest\SUB .taskboard.v1.DeleteTaskResponse\DC2Q\n\
      \\n\
      \WatchTasks\DC2\US.taskboard.v1.WatchTasksRequest\SUB .taskboard.v1.WatchTasksResponse0\SOH\DC2F\n\
      \\aSignOut\DC2\FS.taskboard.v1.SignOutRequest\SUB\GS.taskboard.v1.SignOutResponse\DC2C\n\
      \\ACKWhoAmI\DC2\ESC.taskboard.v1.WhoAmIRequest\SUB\FS.taskboard.v1.WhoAmIResponse"
instance Data.ProtoLens.Service.Types.HasMethodImpl TaskService "createTask" where
  type MethodName TaskService "createTask" = "CreateTask"
  type MethodInput TaskService "createTask" = CreateTaskRequest
  type MethodOutput TaskService "createTask" = CreateTaskResponse
  type MethodStreamingType TaskService "createTask" = 'Data.ProtoLens.Service.Types.NonStreaming
instance Data.ProtoLens.Service.Types.HasMethodImpl TaskService "listTasks" where
  type MethodName TaskService "listTasks" = "ListTasks"
  type MethodInput TaskService "listTasks" = ListTasksRequest
  type MethodOutput TaskService "listTasks" = ListTasksResponse
  type MethodStreamingType TaskService "listTasks" = 'Data.ProtoLens.Service.Types.NonStreaming
instance Data.ProtoLens.Service.Types.HasMethodImpl TaskService "changeTaskStatus" where
  type MethodName TaskService "changeTaskStatus" = "ChangeTaskStatus"
  type MethodInput TaskService "changeTaskStatus" = ChangeTaskStatusRequest
  type MethodOutput TaskService "changeTaskStatus" = ChangeTaskStatusResponse
  type MethodStreamingType TaskService "changeTaskStatus" = 'Data.ProtoLens.Service.Types.NonStreaming
instance Data.ProtoLens.Service.Types.HasMethodImpl TaskService "deleteTask" where
  type MethodName TaskService "deleteTask" = "DeleteTask"
  type MethodInput TaskService "deleteTask" = DeleteTaskRequest
  type MethodOutput TaskService "deleteTask" = DeleteTaskResponse
  type MethodStreamingType TaskService "deleteTask" = 'Data.ProtoLens.Service.Types.NonStreaming
instance Data.ProtoLens.Service.Types.HasMethodImpl TaskService "watchTasks" where
  type MethodName TaskService "watchTasks" = "WatchTasks"
  type MethodInput TaskService "watchTasks" = WatchTasksRequest
  type MethodOutput TaskService "watchTasks" = WatchTasksResponse
  type MethodStreamingType TaskService "watchTasks" = 'Data.ProtoLens.Service.Types.ServerStreaming
instance Data.ProtoLens.Service.Types.HasMethodImpl TaskService "signOut" where
  type MethodName TaskService "signOut" = "SignOut"
  type MethodInput TaskService "signOut" = SignOutRequest
  type MethodOutput TaskService "signOut" = SignOutResponse
  type MethodStreamingType TaskService "signOut" = 'Data.ProtoLens.Service.Types.NonStreaming
instance Data.ProtoLens.Service.Types.HasMethodImpl TaskService "whoAmI" where
  type MethodName TaskService "whoAmI" = "WhoAmI"
  type MethodInput TaskService "whoAmI" = WhoAmIRequest
  type MethodOutput TaskService "whoAmI" = WhoAmIResponse
  type MethodStreamingType TaskService "whoAmI" = 'Data.ProtoLens.Service.Types.NonStreaming
packedFileDescriptor :: Data.ByteString.ByteString
packedFileDescriptor
  = "\n\
    \\ETBtaskboard/v1/task.proto\DC2\ftaskboard.v1\SUB\USgoogle/protobuf/timestamp.proto\"\141\STX\n\
    \\EOTTask\DC2\SO\n\
    \\STXid\CAN\SOH \SOH(\tR\STXid\DC2\DC4\n\
    \\ENQtitle\CAN\STX \SOH(\tR\ENQtitle\DC20\n\
    \\ACKstatus\CAN\ETX \SOH(\SO2\CAN.taskboard.v1.TaskStatusR\ACKstatus\DC2\GS\n\
    \\n\
    \created_by\CAN\EOT \SOH(\tR\tcreatedBy\DC29\n\
    \\n\
    \created_at\CAN\ENQ \SOH(\v2\SUB.google.protobuf.TimestampR\tcreatedAt\DC29\n\
    \\n\
    \updated_at\CAN\ACK \SOH(\v2\SUB.google.protobuf.TimestampR\tupdatedAt\DC2\CAN\n\
    \\aversion\CAN\a \SOH(\rR\aversion\")\n\
    \\DC1CreateTaskRequest\DC2\DC4\n\
    \\ENQtitle\CAN\SOH \SOH(\tR\ENQtitle\"<\n\
    \\DC2CreateTaskResponse\DC2&\n\
    \\EOTtask\CAN\SOH \SOH(\v2\DC2.taskboard.v1.TaskR\EOTtask\"\DC2\n\
    \\DLEListTasksRequest\"=\n\
    \\DC1ListTasksResponse\DC2(\n\
    \\ENQtasks\CAN\SOH \ETX(\v2\DC2.taskboard.v1.TaskR\ENQtasks\"\134\SOH\n\
    \\ETBChangeTaskStatusRequest\DC2\SO\n\
    \\STXid\CAN\SOH \SOH(\tR\STXid\DC20\n\
    \\ACKstatus\CAN\STX \SOH(\SO2\CAN.taskboard.v1.TaskStatusR\ACKstatus\DC2)\n\
    \\DLEexpected_version\CAN\ETX \SOH(\rR\SIexpectedVersion\"B\n\
    \\CANChangeTaskStatusResponse\DC2&\n\
    \\EOTtask\CAN\SOH \SOH(\v2\DC2.taskboard.v1.TaskR\EOTtask\"#\n\
    \\DC1DeleteTaskRequest\DC2\SO\n\
    \\STXid\CAN\SOH \SOH(\tR\STXid\"\DC4\n\
    \\DC2DeleteTaskResponse\"\DC3\n\
    \\DC1WatchTasksRequest\"\216\SOH\n\
    \\DC2WatchTasksResponse\DC28\n\
    \\bsnapshot\CAN\SOH \SOH(\v2\SUB.taskboard.v1.TaskSnapshotH\NULR\bsnapshot\DC2.\n\
    \\acreated\CAN\STX \SOH(\v2\DC2.taskboard.v1.TaskH\NULR\acreated\DC2.\n\
    \\aupdated\CAN\ETX \SOH(\v2\DC2.taskboard.v1.TaskH\NULR\aupdated\DC2\US\n\
    \\n\
    \deleted_id\CAN\EOT \SOH(\tH\NULR\tdeletedIdB\a\n\
    \\ENQevent\"8\n\
    \\fTaskSnapshot\DC2(\n\
    \\ENQtasks\CAN\SOH \ETX(\v2\DC2.taskboard.v1.TaskR\ENQtasks\"\SI\n\
    \\rWhoAmIRequest\"p\n\
    \\SOWhoAmIResponse\DC2\US\n\
    \\vcommon_name\CAN\SOH \SOH(\tR\n\
    \commonName\DC2\FS\n\
    \\ttransport\CAN\STX \SOH(\tR\ttransport\DC2\US\n\
    \\vhas_session\CAN\ETX \SOH(\bR\n\
    \hasSession\"\DLE\n\
    \\SOSignOutRequest\"\DC1\n\
    \\SISignOutResponse*l\n\
    \\n\
    \TaskStatus\DC2\ESC\n\
    \\ETBTASK_STATUS_UNSPECIFIED\DLE\NUL\DC2\DC4\n\
    \\DLETASK_STATUS_TODO\DLE\SOH\DC2\NAK\n\
    \\DC1TASK_STATUS_DOING\DLE\STX\DC2\DC4\n\
    \\DLETASK_STATUS_DONE\DLE\ETX2\192\EOT\n\
    \\vTaskService\DC2O\n\
    \\n\
    \CreateTask\DC2\US.taskboard.v1.CreateTaskRequest\SUB .taskboard.v1.CreateTaskResponse\DC2L\n\
    \\tListTasks\DC2\RS.taskboard.v1.ListTasksRequest\SUB\US.taskboard.v1.ListTasksResponse\DC2a\n\
    \\DLEChangeTaskStatus\DC2%.taskboard.v1.ChangeTaskStatusRequest\SUB&.taskboard.v1.ChangeTaskStatusResponse\DC2O\n\
    \\n\
    \DeleteTask\DC2\US.taskboard.v1.DeleteTaskRequest\SUB .taskboard.v1.DeleteTaskResponse\DC2Q\n\
    \\n\
    \WatchTasks\DC2\US.taskboard.v1.WatchTasksRequest\SUB .taskboard.v1.WatchTasksResponse0\SOH\DC2F\n\
    \\aSignOut\DC2\FS.taskboard.v1.SignOutRequest\SUB\GS.taskboard.v1.SignOutResponse\DC2C\n\
    \\ACKWhoAmI\DC2\ESC.taskboard.v1.WhoAmIRequest\SUB\FS.taskboard.v1.WhoAmIResponseJ\179\ETB\n\
    \\ACK\DC2\EOT\NUL\NULX\SUB\n\
    \\b\n\
    \\SOH\f\DC2\ETX\NUL\NUL\DC2\n\
    \\b\n\
    \\SOH\STX\DC2\ETX\STX\NUL\NAK\n\
    \\t\n\
    \\STX\ETX\NUL\DC2\ETX\EOT\NUL)\n\
    \\174\SOH\n\
    \\STX\ACK\NUL\DC2\EOT\b\NUL\DC3\SOH\SUB\161\SOH \237\148\132\235\161\160\237\138\184\236\151\148\235\147\156\236\153\128 \235\176\177\236\151\148\235\147\156\234\176\128 \234\179\181\236\156\160\237\149\152\235\138\148 \236\156\160\236\157\188\237\149\156 \234\179\132\236\149\189\236\158\133\235\139\136\235\139\164.\n\
    \ \234\176\153\236\157\128 \236\132\156\235\185\132\236\138\164\234\176\128 gRPC-Web, gRPC(HTTP/2), gRPC(HTTP/3)\235\161\156 \235\143\153\236\139\156\236\151\144 \235\133\184\236\182\156\235\144\169\235\139\136\235\139\164.\n\
    \\n\
    \\n\
    \\n\
    \\ETX\ACK\NUL\SOH\DC2\ETX\b\b\DC3\n\
    \\v\n\
    \\EOT\ACK\NUL\STX\NUL\DC2\ETX\t\STXA\n\
    \\f\n\
    \\ENQ\ACK\NUL\STX\NUL\SOH\DC2\ETX\t\ACK\DLE\n\
    \\f\n\
    \\ENQ\ACK\NUL\STX\NUL\STX\DC2\ETX\t\DC1\"\n\
    \\f\n\
    \\ENQ\ACK\NUL\STX\NUL\ETX\DC2\ETX\t-?\n\
    \\v\n\
    \\EOT\ACK\NUL\STX\SOH\DC2\ETX\n\
    \\STX>\n\
    \\f\n\
    \\ENQ\ACK\NUL\STX\SOH\SOH\DC2\ETX\n\
    \\ACK\SI\n\
    \\f\n\
    \\ENQ\ACK\NUL\STX\SOH\STX\DC2\ETX\n\
    \\DLE \n\
    \\f\n\
    \\ENQ\ACK\NUL\STX\SOH\ETX\DC2\ETX\n\
    \+<\n\
    \\v\n\
    \\EOT\ACK\NUL\STX\STX\DC2\ETX\v\STXS\n\
    \\f\n\
    \\ENQ\ACK\NUL\STX\STX\SOH\DC2\ETX\v\ACK\SYN\n\
    \\f\n\
    \\ENQ\ACK\NUL\STX\STX\STX\DC2\ETX\v\ETB.\n\
    \\f\n\
    \\ENQ\ACK\NUL\STX\STX\ETX\DC2\ETX\v9Q\n\
    \\v\n\
    \\EOT\ACK\NUL\STX\ETX\DC2\ETX\f\STXA\n\
    \\f\n\
    \\ENQ\ACK\NUL\STX\ETX\SOH\DC2\ETX\f\ACK\DLE\n\
    \\f\n\
    \\ENQ\ACK\NUL\STX\ETX\STX\DC2\ETX\f\DC1\"\n\
    \\f\n\
    \\ENQ\ACK\NUL\STX\ETX\ETX\DC2\ETX\f-?\n\
    \e\n\
    \\EOT\ACK\NUL\STX\EOT\DC2\ETX\SO\STXH\SUBX \236\178\171 \235\169\148\236\139\156\236\167\128\235\138\148 \237\149\173\236\131\129 snapshot\236\157\180\234\179\160, \236\157\180\237\155\132\236\151\144\235\138\148 \235\179\128\234\178\189 \236\130\172\237\149\173\235\167\140 \236\160\132\235\139\172\235\144\169\235\139\136\235\139\164.\n\
    \\n\
    \\f\n\
    \\ENQ\ACK\NUL\STX\EOT\SOH\DC2\ETX\SO\ACK\DLE\n\
    \\f\n\
    \\ENQ\ACK\NUL\STX\EOT\STX\DC2\ETX\SO\DC1\"\n\
    \\f\n\
    \\ENQ\ACK\NUL\STX\EOT\ACK\DC2\ETX\SO-3\n\
    \\f\n\
    \\ENQ\ACK\NUL\STX\EOT\ETX\DC2\ETX\SO4F\n\
    \G\n\
    \\EOT\ACK\NUL\STX\ENQ\DC2\ETX\DLE\STX8\SUB: \237\152\184\236\182\156\236\158\144\236\157\152 \235\170\168\235\147\160 \235\184\140\235\157\188\236\154\176\236\160\128 \236\132\184\236\133\152\236\157\132 \235\129\157\235\131\133\235\139\136\235\139\164.\n\
    \\n\
    \\f\n\
    \\ENQ\ACK\NUL\STX\ENQ\SOH\DC2\ETX\DLE\ACK\r\n\
    \\f\n\
    \\ENQ\ACK\NUL\STX\ENQ\STX\DC2\ETX\DLE\SO\FS\n\
    \\f\n\
    \\ENQ\ACK\NUL\STX\ENQ\ETX\DC2\ETX\DLE'6\n\
    \i\n\
    \\EOT\ACK\NUL\STX\ACK\DC2\ETX\DC2\STX5\SUB\\ \236\132\156\235\178\132\234\176\128 \235\179\184 \237\152\184\236\182\156\236\158\144(\237\129\180\235\157\188\236\157\180\236\150\184\237\138\184 \236\157\184\236\166\157\236\132\156 CN)\236\153\128 \236\160\132\236\134\161 \235\176\169\236\139\157\236\157\132 \235\143\140\235\160\164\236\164\141\235\139\136\235\139\164.\n\
    \\n\
    \\f\n\
    \\ENQ\ACK\NUL\STX\ACK\SOH\DC2\ETX\DC2\ACK\f\n\
    \\f\n\
    \\ENQ\ACK\NUL\STX\ACK\STX\DC2\ETX\DC2\r\SUB\n\
    \\f\n\
    \\ENQ\ACK\NUL\STX\ACK\ETX\DC2\ETX\DC2%3\n\
    \\n\
    \\n\
    \\STX\ENQ\NUL\DC2\EOT\NAK\NUL\SUB\SOH\n\
    \\n\
    \\n\
    \\ETX\ENQ\NUL\SOH\DC2\ETX\NAK\ENQ\SI\n\
    \\f\n\
    \\ENQ\ENQ\NUL\STX\NUL\SOH\DC2\ETX\SYN\STX\EM\n\
    \\v\n\
    \\EOT\ENQ\NUL\STX\NUL\DC2\ETX\SYN\STX\RS\n\
    \\f\n\
    \\ENQ\ENQ\NUL\STX\NUL\STX\DC2\ETX\SYN\FS\GS\n\
    \\f\n\
    \\ENQ\ENQ\NUL\STX\SOH\SOH\DC2\ETX\ETB\STX\DC2\n\
    \\v\n\
    \\EOT\ENQ\NUL\STX\SOH\DC2\ETX\ETB\STX\ETB\n\
    \\f\n\
    \\ENQ\ENQ\NUL\STX\SOH\STX\DC2\ETX\ETB\NAK\SYN\n\
    \\f\n\
    \\ENQ\ENQ\NUL\STX\STX\SOH\DC2\ETX\CAN\STX\DC3\n\
    \\v\n\
    \\EOT\ENQ\NUL\STX\STX\DC2\ETX\CAN\STX\CAN\n\
    \\f\n\
    \\ENQ\ENQ\NUL\STX\STX\STX\DC2\ETX\CAN\SYN\ETB\n\
    \\f\n\
    \\ENQ\ENQ\NUL\STX\ETX\SOH\DC2\ETX\EM\STX\DC2\n\
    \\v\n\
    \\EOT\ENQ\NUL\STX\ETX\DC2\ETX\EM\STX\ETB\n\
    \\f\n\
    \\ENQ\ENQ\NUL\STX\ETX\STX\DC2\ETX\EM\NAK\SYN\n\
    \\n\
    \\n\
    \\STX\EOT\NUL\DC2\EOT\FS\NUL%\SOH\n\
    \\n\
    \\n\
    \\ETX\EOT\NUL\SOH\DC2\ETX\FS\b\f\n\
    \\f\n\
    \\ENQ\EOT\NUL\STX\NUL\ENQ\DC2\ETX\GS\STX\b\n\
    \\v\n\
    \\EOT\EOT\NUL\STX\NUL\DC2\ETX\GS\STX\DLE\n\
    \\f\n\
    \\ENQ\EOT\NUL\STX\NUL\SOH\DC2\ETX\GS\t\v\n\
    \\f\n\
    \\ENQ\EOT\NUL\STX\NUL\ETX\DC2\ETX\GS\SO\SI\n\
    \\f\n\
    \\ENQ\EOT\NUL\STX\SOH\ENQ\DC2\ETX\RS\STX\b\n\
    \\v\n\
    \\EOT\EOT\NUL\STX\SOH\DC2\ETX\RS\STX\DC3\n\
    \\f\n\
    \\ENQ\EOT\NUL\STX\SOH\SOH\DC2\ETX\RS\t\SO\n\
    \\f\n\
    \\ENQ\EOT\NUL\STX\SOH\ETX\DC2\ETX\RS\DC1\DC2\n\
    \\f\n\
    \\ENQ\EOT\NUL\STX\STX\ACK\DC2\ETX\US\STX\f\n\
    \\v\n\
    \\EOT\EOT\NUL\STX\STX\DC2\ETX\US\STX\CAN\n\
    \\f\n\
    \\ENQ\EOT\NUL\STX\STX\SOH\DC2\ETX\US\r\DC3\n\
    \\f\n\
    \\ENQ\EOT\NUL\STX\STX\ETX\DC2\ETX\US\SYN\ETB\n\
    \\f\n\
    \\ENQ\EOT\NUL\STX\ETX\ENQ\DC2\ETX \STX\b\n\
    \\v\n\
    \\EOT\EOT\NUL\STX\ETX\DC2\ETX \STX\CAN\n\
    \\f\n\
    \\ENQ\EOT\NUL\STX\ETX\SOH\DC2\ETX \t\DC3\n\
    \\f\n\
    \\ENQ\EOT\NUL\STX\ETX\ETX\DC2\ETX \SYN\ETB\n\
    \\f\n\
    \\ENQ\EOT\NUL\STX\EOT\ACK\DC2\ETX!\STX\ESC\n\
    \\v\n\
    \\EOT\EOT\NUL\STX\EOT\DC2\ETX!\STX+\n\
    \\f\n\
    \\ENQ\EOT\NUL\STX\EOT\SOH\DC2\ETX!\FS&\n\
    \\f\n\
    \\ENQ\EOT\NUL\STX\EOT\ETX\DC2\ETX!)*\n\
    \\f\n\
    \\ENQ\EOT\NUL\STX\ENQ\ACK\DC2\ETX\"\STX\ESC\n\
    \\v\n\
    \\EOT\EOT\NUL\STX\ENQ\DC2\ETX\"\STX+\n\
    \\f\n\
    \\ENQ\EOT\NUL\STX\ENQ\SOH\DC2\ETX\"\FS&\n\
    \\f\n\
    \\ENQ\EOT\NUL\STX\ENQ\ETX\DC2\ETX\")*\n\
    \\f\n\
    \\ENQ\EOT\NUL\STX\ACK\ENQ\DC2\ETX$\STX\b\n\
    \^\n\
    \\EOT\EOT\NUL\STX\ACK\DC2\ETX$\STX\NAK\SUBQ \235\179\128\234\178\189\235\144\160 \235\149\140\235\167\136\235\139\164 1\236\148\169 \236\166\157\234\176\128\237\149\152\235\169\176, \235\143\153\236\139\156 \236\136\152\236\160\149 \234\176\144\236\167\128\236\151\144 \236\130\172\236\154\169\235\144\169\235\139\136\235\139\164.\n\
    \\n\
    \\f\n\
    \\ENQ\EOT\NUL\STX\ACK\SOH\DC2\ETX$\t\DLE\n\
    \\f\n\
    \\ENQ\EOT\NUL\STX\ACK\ETX\DC2\ETX$\DC3\DC4\n\
    \\n\
    \\n\
    \\STX\EOT\SOH\DC2\EOT'\NUL)\SOH\n\
    \\n\
    \\n\
    \\ETX\EOT\SOH\SOH\DC2\ETX'\b\EM\n\
    \\f\n\
    \\ENQ\EOT\SOH\STX\NUL\ENQ\DC2\ETX(\STX\b\n\
    \\v\n\
    \\EOT\EOT\SOH\STX\NUL\DC2\ETX(\STX\DC3\n\
    \\f\n\
    \\ENQ\EOT\SOH\STX\NUL\SOH\DC2\ETX(\t\SO\n\
    \\f\n\
    \\ENQ\EOT\SOH\STX\NUL\ETX\DC2\ETX(\DC1\DC2\n\
    \\n\
    \\n\
    \\STX\EOT\STX\DC2\EOT*\NUL,\SOH\n\
    \\n\
    \\n\
    \\ETX\EOT\STX\SOH\DC2\ETX*\b\SUB\n\
    \\f\n\
    \\ENQ\EOT\STX\STX\NUL\ACK\DC2\ETX+\STX\ACK\n\
    \\v\n\
    \\EOT\EOT\STX\STX\NUL\DC2\ETX+\STX\DLE\n\
    \\f\n\
    \\ENQ\EOT\STX\STX\NUL\SOH\DC2\ETX+\a\v\n\
    \\f\n\
    \\ENQ\EOT\STX\STX\NUL\ETX\DC2\ETX+\SO\SI\n\
    \\t\n\
    \\STX\EOT\ETX\DC2\ETX.\NUL\ESC\n\
    \\n\
    \\n\
    \\ETX\EOT\ETX\SOH\DC2\ETX.\b\CAN\n\
    \\n\
    \\n\
    \\STX\EOT\EOT\DC2\EOT/\NUL1\SOH\n\
    \\n\
    \\n\
    \\ETX\EOT\EOT\SOH\DC2\ETX/\b\EM\n\
    \\f\n\
    \\ENQ\EOT\EOT\STX\NUL\EOT\DC2\ETX0\STX\n\
    \\n\
    \\v\n\
    \\EOT\EOT\EOT\STX\NUL\DC2\ETX0\STX\SUB\n\
    \\f\n\
    \\ENQ\EOT\EOT\STX\NUL\ACK\DC2\ETX0\v\SI\n\
    \\f\n\
    \\ENQ\EOT\EOT\STX\NUL\SOH\DC2\ETX0\DLE\NAK\n\
    \\f\n\
    \\ENQ\EOT\EOT\STX\NUL\ETX\DC2\ETX0\CAN\EM\n\
    \\n\
    \\n\
    \\STX\EOT\ENQ\DC2\EOT3\NUL8\SOH\n\
    \\n\
    \\n\
    \\ETX\EOT\ENQ\SOH\DC2\ETX3\b\US\n\
    \\f\n\
    \\ENQ\EOT\ENQ\STX\NUL\ENQ\DC2\ETX4\STX\b\n\
    \\v\n\
    \\EOT\EOT\ENQ\STX\NUL\DC2\ETX4\STX\DLE\n\
    \\f\n\
    \\ENQ\EOT\ENQ\STX\NUL\SOH\DC2\ETX4\t\v\n\
    \\f\n\
    \\ENQ\EOT\ENQ\STX\NUL\ETX\DC2\ETX4\SO\SI\n\
    \\f\n\
    \\ENQ\EOT\ENQ\STX\SOH\ACK\DC2\ETX5\STX\f\n\
    \\v\n\
    \\EOT\EOT\ENQ\STX\SOH\DC2\ETX5\STX\CAN\n\
    \\f\n\
    \\ENQ\EOT\ENQ\STX\SOH\SOH\DC2\ETX5\r\DC3\n\
    \\f\n\
    \\ENQ\EOT\ENQ\STX\SOH\ETX\DC2\ETX5\SYN\ETB\n\
    \\f\n\
    \\ENQ\EOT\ENQ\STX\STX\ENQ\DC2\ETX7\STX\b\n\
    \d\n\
    \\EOT\EOT\ENQ\STX\STX\DC2\ETX7\STX\RS\SUBW \237\129\180\235\157\188\236\157\180\236\150\184\237\138\184\234\176\128 \235\167\136\236\167\128\235\167\137\236\156\188\235\161\156 \235\179\184 \235\178\132\236\160\132. \236\132\156\235\178\132\236\157\152 \235\178\132\236\160\132\234\179\188 \235\139\164\235\165\180\235\169\180 ABORTED.\n\
    \\n\
    \\f\n\
    \\ENQ\EOT\ENQ\STX\STX\SOH\DC2\ETX7\t\EM\n\
    \\f\n\
    \\ENQ\EOT\ENQ\STX\STX\ETX\DC2\ETX7\FS\GS\n\
    \\n\
    \\n\
    \\STX\EOT\ACK\DC2\EOT9\NUL;\SOH\n\
    \\n\
    \\n\
    \\ETX\EOT\ACK\SOH\DC2\ETX9\b \n\
    \\f\n\
    \\ENQ\EOT\ACK\STX\NUL\ACK\DC2\ETX:\STX\ACK\n\
    \\v\n\
    \\EOT\EOT\ACK\STX\NUL\DC2\ETX:\STX\DLE\n\
    \\f\n\
    \\ENQ\EOT\ACK\STX\NUL\SOH\DC2\ETX:\a\v\n\
    \\f\n\
    \\ENQ\EOT\ACK\STX\NUL\ETX\DC2\ETX:\SO\SI\n\
    \\n\
    \\n\
    \\STX\EOT\a\DC2\EOT=\NUL?\SOH\n\
    \\n\
    \\n\
    \\ETX\EOT\a\SOH\DC2\ETX=\b\EM\n\
    \\f\n\
    \\ENQ\EOT\a\STX\NUL\ENQ\DC2\ETX>\STX\b\n\
    \\v\n\
    \\EOT\EOT\a\STX\NUL\DC2\ETX>\STX\DLE\n\
    \\f\n\
    \\ENQ\EOT\a\STX\NUL\SOH\DC2\ETX>\t\v\n\
    \\f\n\
    \\ENQ\EOT\a\STX\NUL\ETX\DC2\ETX>\SO\SI\n\
    \\t\n\
    \\STX\EOT\b\DC2\ETX@\NUL\GS\n\
    \\n\
    \\n\
    \\ETX\EOT\b\SOH\DC2\ETX@\b\SUB\n\
    \\t\n\
    \\STX\EOT\t\DC2\ETXB\NUL\FS\n\
    \\n\
    \\n\
    \\ETX\EOT\t\SOH\DC2\ETXB\b\EM\n\
    \\n\
    \\n\
    \\STX\EOT\n\
    \\DC2\EOTC\NULJ\SOH\n\
    \\n\
    \\n\
    \\ETX\EOT\n\
    \\SOH\DC2\ETXC\b\SUB\n\
    \\f\n\
    \\EOT\EOT\n\
    \\b\NUL\DC2\EOTD\STXI\ETX\n\
    \\f\n\
    \\ENQ\EOT\n\
    \\b\NUL\SOH\DC2\ETXD\b\r\n\
    \\f\n\
    \\ENQ\EOT\n\
    \\STX\NUL\ACK\DC2\ETXE\EOT\DLE\n\
    \\v\n\
    \\EOT\EOT\n\
    \\STX\NUL\DC2\ETXE\EOT\RS\n\
    \\f\n\
    \\ENQ\EOT\n\
    \\STX\NUL\SOH\DC2\ETXE\DC1\EM\n\
    \\f\n\
    \\ENQ\EOT\n\
    \\STX\NUL\ETX\DC2\ETXE\FS\GS\n\
    \\f\n\
    \\ENQ\EOT\n\
    \\STX\SOH\ACK\DC2\ETXF\EOT\b\n\
    \\v\n\
    \\EOT\EOT\n\
    \\STX\SOH\DC2\ETXF\EOT\NAK\n\
    \\f\n\
    \\ENQ\EOT\n\
    \\STX\SOH\SOH\DC2\ETXF\t\DLE\n\
    \\f\n\
    \\ENQ\EOT\n\
    \\STX\SOH\ETX\DC2\ETXF\DC3\DC4\n\
    \\f\n\
    \\ENQ\EOT\n\
    \\STX\STX\ACK\DC2\ETXG\EOT\b\n\
    \\v\n\
    \\EOT\EOT\n\
    \\STX\STX\DC2\ETXG\EOT\NAK\n\
    \\f\n\
    \\ENQ\EOT\n\
    \\STX\STX\SOH\DC2\ETXG\t\DLE\n\
    \\f\n\
    \\ENQ\EOT\n\
    \\STX\STX\ETX\DC2\ETXG\DC3\DC4\n\
    \\f\n\
    \\ENQ\EOT\n\
    \\STX\ETX\ENQ\DC2\ETXH\EOT\n\
    \\n\
    \\v\n\
    \\EOT\EOT\n\
    \\STX\ETX\DC2\ETXH\EOT\SUB\n\
    \\f\n\
    \\ENQ\EOT\n\
    \\STX\ETX\SOH\DC2\ETXH\v\NAK\n\
    \\f\n\
    \\ENQ\EOT\n\
    \\STX\ETX\ETX\DC2\ETXH\CAN\EM\n\
    \\n\
    \\n\
    \\STX\EOT\v\DC2\EOTK\NULM\SOH\n\
    \\n\
    \\n\
    \\ETX\EOT\v\SOH\DC2\ETXK\b\DC4\n\
    \\f\n\
    \\ENQ\EOT\v\STX\NUL\EOT\DC2\ETXL\STX\n\
    \\n\
    \\v\n\
    \\EOT\EOT\v\STX\NUL\DC2\ETXL\STX\SUB\n\
    \\f\n\
    \\ENQ\EOT\v\STX\NUL\ACK\DC2\ETXL\v\SI\n\
    \\f\n\
    \\ENQ\EOT\v\STX\NUL\SOH\DC2\ETXL\DLE\NAK\n\
    \\f\n\
    \\ENQ\EOT\v\STX\NUL\ETX\DC2\ETXL\CAN\EM\n\
    \\t\n\
    \\STX\EOT\f\DC2\ETXO\NUL\CAN\n\
    \\n\
    \\n\
    \\ETX\EOT\f\SOH\DC2\ETXO\b\NAK\n\
    \\n\
    \\n\
    \\STX\EOT\r\DC2\EOTP\NULU\SOH\n\
    \\n\
    \\n\
    \\ETX\EOT\r\SOH\DC2\ETXP\b\SYN\n\
    \\f\n\
    \\ENQ\EOT\r\STX\NUL\ENQ\DC2\ETXQ\STX\b\n\
    \\v\n\
    \\EOT\EOT\r\STX\NUL\DC2\ETXQ\STX\EM\n\
    \\f\n\
    \\ENQ\EOT\r\STX\NUL\SOH\DC2\ETXQ\t\DC4\n\
    \\f\n\
    \\ENQ\EOT\r\STX\NUL\ETX\DC2\ETXQ\ETB\CAN\n\
    \\f\n\
    \\ENQ\EOT\r\STX\SOH\ENQ\DC2\ETXR\STX\b\n\
    \\v\n\
    \\EOT\EOT\r\STX\SOH\DC2\ETXR\STX\ETB\n\
    \\f\n\
    \\ENQ\EOT\r\STX\SOH\SOH\DC2\ETXR\t\DC2\n\
    \\f\n\
    \\ENQ\EOT\r\STX\SOH\ETX\DC2\ETXR\NAK\SYN\n\
    \\f\n\
    \\ENQ\EOT\r\STX\STX\ENQ\DC2\ETXT\STX\ACK\n\
    \L\n\
    \\EOT\EOT\r\STX\STX\DC2\ETXT\STX\ETB\SUB? \236\157\184\236\166\157\236\132\156\234\176\128 \236\149\132\235\139\136\235\157\188 \236\132\184\236\133\152 \236\191\160\237\130\164\235\161\156 \236\157\184\236\166\157\237\150\136\236\156\188\235\169\180 true.\n\
    \\n\
    \\f\n\
    \\ENQ\EOT\r\STX\STX\SOH\DC2\ETXT\a\DC2\n\
    \\f\n\
    \\ENQ\EOT\r\STX\STX\ETX\DC2\ETXT\NAK\SYN\n\
    \\t\n\
    \\STX\EOT\SO\DC2\ETXW\NUL\EM\n\
    \\n\
    \\n\
    \\ETX\EOT\SO\SOH\DC2\ETXW\b\SYN\n\
    \\t\n\
    \\STX\EOT\SI\DC2\ETXX\NUL\SUB\n\
    \\n\
    \\n\
    \\ETX\EOT\SI\SOH\DC2\ETXX\b\ETBb\ACKproto3"