use starknet::syscalls::deploy_syscall;
use starknet::testing::{pop_log, set_contract_address};
use starknet::{ContractAddress, SyscallResultTrait};
use super::{IInvoicePaymentsDispatcher, IInvoicePaymentsDispatcherTrait, IInvoicePaymentsSafeDispatcher, IInvoicePaymentsSafeDispatcherTrait, InvoicePayments};

#[starknet::interface]
trait ITestToken<T> {
    fn transfer_from(ref self: T, sender: ContractAddress, recipient: ContractAddress, amount: u256) -> bool;
    fn approve(ref self: T, spender: ContractAddress, amount: u256) -> bool;
    fn balance_of(self: @T, account: ContractAddress) -> u256;
    fn mint(ref self: T, to: ContractAddress, amount: u256);
    /// 0: normal. 1: says no without failing. 2: calls `pay` again from inside the transfer.
    fn set_mode(ref self: T, mode: u8);
}

#[starknet::contract]
mod TestToken {
    use starknet::storage::{Map, StorageMapReadAccess, StorageMapWriteAccess, StoragePointerReadAccess, StoragePointerWriteAccess};
    use starknet::{ContractAddress, get_caller_address};
    use super::super::{IInvoicePaymentsDispatcher, IInvoicePaymentsDispatcherTrait};

    #[storage]
    struct Storage {
        balances: Map<ContractAddress, u256>,
        allowances: Map<(ContractAddress, ContractAddress), u256>,
        mode: u8,
    }

    #[abi(embed_v0)]
    impl TestTokenImpl of super::ITestToken<ContractState> {
        fn transfer_from(ref self: ContractState, sender: ContractAddress, recipient: ContractAddress, amount: u256) -> bool {
            if self.mode.read() == 1 {
                return false;
            }
            if self.mode.read() == 2 {
                IInvoicePaymentsDispatcher { contract_address: get_caller_address() }.pay(recipient, amount, 'inv-1');
            }
            let allowed = self.allowances.read((sender, get_caller_address()));
            assert(allowed >= amount, 'NOT_APPROVED');
            assert(self.balances.read(sender) >= amount, 'NOT_ENOUGH');
            self.allowances.write((sender, get_caller_address()), allowed - amount);
            self.balances.write(sender, self.balances.read(sender) - amount);
            self.balances.write(recipient, self.balances.read(recipient) + amount);
            true
        }
        fn approve(ref self: ContractState, spender: ContractAddress, amount: u256) -> bool {
            self.allowances.write((get_caller_address(), spender), amount);
            true
        }
        fn balance_of(self: @ContractState, account: ContractAddress) -> u256 {
            self.balances.read(account)
        }
        fn mint(ref self: ContractState, to: ContractAddress, amount: u256) {
            self.balances.write(to, self.balances.read(to) + amount);
        }
        fn set_mode(ref self: ContractState, mode: u8) {
            self.mode.write(mode);
        }
    }
}

fn payer() -> ContractAddress {
    0x111.try_into().unwrap()
}
fn merchant() -> ContractAddress {
    0x222.try_into().unwrap()
}

// A payer with 100 who has approved `approved`.
fn setup(approved: u256) -> (ITestTokenDispatcher, IInvoicePaymentsDispatcher, IInvoicePaymentsSafeDispatcher) {
    let (token, _) = deploy_syscall(TestToken::TEST_CLASS_HASH.try_into().unwrap(), 0, array![].span(), false).unwrap_syscall();
    let (pay, _) = deploy_syscall(InvoicePayments::TEST_CLASS_HASH.try_into().unwrap(), 0, array![token.into()].span(), false).unwrap_syscall();
    let coin = ITestTokenDispatcher { contract_address: token };
    coin.mint(payer(), 100);
    set_contract_address(payer());
    coin.approve(pay, approved);
    (coin, IInvoicePaymentsDispatcher { contract_address: pay }, IInvoicePaymentsSafeDispatcher { contract_address: pay })
}

fn refused(result: Result<(), Array<felt252>>, why: felt252) {
    match result {
        Result::Ok(_) => panic!("should have been refused"),
        Result::Err(data) => assert(*data.at(0) == why, *data.at(0)),
    }
}

#[test]
fn pays_the_merchant_and_says_so() {
    let (coin, pay, _) = setup(30);
    assert(pay.token() == coin.contract_address, 'token');
    assert(pay.payer_of(merchant(), 30, 'inv-1').into() == 0, 'unpaid');
    pay.pay(merchant(), 30, 'inv-1');
    assert(coin.balance_of(merchant()) == 30, 'merchant');
    assert(coin.balance_of(payer()) == 70, 'payer');
    assert(coin.balance_of(pay.contract_address) == 0, 'keeps nothing');
    assert(pay.payer_of(merchant(), 30, 'inv-1') == payer(), 'recorded');
    match pop_log::<InvoicePayments::Event>(pay.contract_address).unwrap() {
        InvoicePayments::Event::InvoicePaid(event) => {
            assert(event.reference == 'inv-1' && event.merchant == merchant() && event.payer == payer(), 'who');
            assert(event.token == coin.contract_address && event.amount == 30, 'what');
        },
    }
    assert(pop_log::<InvoicePayments::Event>(pay.contract_address).is_none(), 'one event');
}

#[test]
#[feature("safe_dispatcher")]
fn refuses_a_second_payment() {
    let (coin, pay, safe) = setup(60);
    pay.pay(merchant(), 30, 'inv-1');
    refused(safe.pay(merchant(), 30, 'inv-1'), 'ALREADY_PAID');
    assert(coin.balance_of(merchant()) == 30, 'once');
}

#[test]
fn another_amount_or_wallet_does_not_block_the_invoice() {
    let (coin, pay, _) = setup(100);
    pay.pay(merchant(), 1, 'inv-1');
    pay.pay(0x333.try_into().unwrap(), 30, 'inv-1');
    pay.pay(merchant(), 30, 'inv-1');
    assert(coin.balance_of(merchant()) == 31, 'paid');
}

#[test]
#[feature("safe_dispatcher")]
fn refuses_empty_values() {
    let (_, _, safe) = setup(100);
    refused(safe.pay(0.try_into().unwrap(), 30, 'inv-1'), 'MERCHANT_ZERO');
    refused(safe.pay(payer(), 30, 'inv-1'), 'PAYER_IS_MERCHANT');
    refused(safe.pay(merchant(), 0, 'inv-1'), 'AMOUNT_ZERO');
    refused(safe.pay(merchant(), 30, 0), 'REFERENCE_ZERO');
}

#[test]
#[feature("safe_dispatcher")]
fn takes_nothing_without_approval_or_money() {
    let (coin, _, safe) = setup(10);
    refused(safe.pay(merchant(), 30, 'inv-1'), 'NOT_APPROVED');
    coin.approve(safe.contract_address, 500);
    refused(safe.pay(merchant(), 101, 'inv-1'), 'NOT_ENOUGH');
    assert(coin.balance_of(merchant()) == 0, 'nothing moved');
}

#[test]
#[feature("safe_dispatcher")]
fn a_token_that_says_no_or_calls_back_is_refused() {
    let (coin, _, safe) = setup(100);
    coin.set_mode(1);
    refused(safe.pay(merchant(), 30, 'inv-1'), 'TRANSFER_FAILED');
    coin.set_mode(2);
    // The second entry is made by the token, which is its own payer, and finds the invoice already taken.
    refused(safe.pay(merchant(), 30, 'inv-1'), 'ALREADY_PAID');
}

#[test]
fn needs_a_token() {
    assert(deploy_syscall(InvoicePayments::TEST_CLASS_HASH.try_into().unwrap(), 0, array![0].span(), false).is_err(), 'zero token');
}
