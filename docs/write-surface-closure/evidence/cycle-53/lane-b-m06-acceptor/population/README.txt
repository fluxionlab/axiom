How it was run (scratch directory with the scripts in pop/, repository root of a clean clone as <clone>):
1. git checkout --detach 0ce7c06 in <clone>; in src/runtime/audit.mbt and src/runtime/business_transaction.mbt rename the definitions of the 12
   symbols (the write methods of BusinessTransactionScope, StorageTransactionScope and TransactionalAuditContext, and
   Controller::run_in_storage_transaction) to zzq_<name>.
2. python3 -I pop/derive.py <clone>   renames the calls the compiler reports, until it reports none; writes pop/sites.json.
3. python3 -I pop/units.py            sorts the calls into top-level declarations; python3 -I pop/compare.py compares with the worker's table.
output.txt: at 0ce7c06. after-af29440.txt: steps 1 to 3 at af29440 (10 symbols are left).
