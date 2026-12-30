signature UTXO =
sig
  type txid = string
  type outpoint = { txid : txid, index : int }
  type txout = { value : IntInf.int, scriptPubKey : string }
  type txin  = { prevout : outpoint, scriptSig : string, sequence : Word32.word }
  type tx = { version  : Word32.word
            , inputs   : txin list
            , outputs  : txout list
            , locktime : Word32.word }

  exception DoubleSpend
  exception Overspend
  exception DuplicateOutput   (* tx would create an outpoint that is still unspent *)
  exception InvalidTx of string

  type utxo

  (* ---- construction / queries ---- *)
  val empty       : unit -> utxo
  val lookup      : utxo -> outpoint -> txout option
  val member      : utxo -> outpoint -> bool
  val size        : utxo -> int
  val toList      : utxo -> (outpoint * txout) list
  val outpointsOf : utxo -> outpoint list
  (* total satoshi value held in the set *)
  val totalValue  : utxo -> IntInf.int
  (* total value of unspent outputs whose scriptPubKey matches the predicate *)
  val balance     : utxo -> (string -> bool) -> IntInf.int

  (* ---- transaction processing ---- *)
  (* 64 lowercase hex digits: SHA-256 over every field of the transaction, with
     strings length-prefixed, so transactions that differ anywhere get distinct
     ids. This is not Bitcoin's wire serialization, so the ids of real Bitcoin
     transactions are not reproduced. *)
  val txid     : tx -> txid
  (* Structural validation: empty outputs, non-positive output values, and
     duplicate inputs all raise InvalidTx. (Coinbase = no inputs is allowed.) *)
  val validate : tx -> unit
  (* The miner fee = sum(inputs spent) - sum(outputs), never negative. Validates
     first; raises InvalidTx, DoubleSpend if an input is missing, or Overspend
     if the outputs exceed the inputs. Coinbase transactions have no fee
     (returns 0). *)
  val fee      : utxo -> tx -> IntInf.int

  (* Apply a single transaction (validates first). Raises DoubleSpend /
     Overspend / InvalidTx on failure, and DuplicateOutput if an output it
     creates is already in the set, i.e. an identical transaction was applied
     before and is not fully spent (the BIP-30 rule). Give two otherwise equal
     coinbases different locktimes to tell them apart. *)
  val apply    : utxo -> tx -> utxo
  (* Non-raising variant: NONE on any failure. *)
  val tryApply : utxo -> tx -> utxo option
  (* Apply a list of transactions in order (a block); fails atomically — if any
     tx fails the whole block is rejected and the original set is returned via
     the exception path (use tryApplyBlock for the option form). *)
  val applyBlock    : utxo -> tx list -> utxo
  val tryApplyBlock : utxo -> tx list -> utxo option
end
