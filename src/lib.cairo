//! Pays a Paeyme invoice in USDC, straight from the customer to the merchant.
//!
//! The customer's wallet signs one transaction with two calls: approve this contract for the exact
//! amount, then `pay`. Both happen or neither does. The contract holds no money, has no owner and
//! can't be changed after it is deployed.
use starknet::ContractAddress;

#[starknet::interface]
pub trait IERC20<T> {
    fn transfer_from(ref self: T, sender: ContractAddress, recipient: ContractAddress, amount: u256) -> bool;
}

#[starknet::interface]
pub trait IInvoicePayments<T> {
    fn pay(ref self: T, merchant: ContractAddress, amount: u256, reference: felt252);
    /// Who paid exactly this, or zero if nobody has.
    fn payer_of(self: @T, merchant: ContractAddress, amount: u256, reference: felt252) -> ContractAddress;
    fn token(self: @T) -> ContractAddress;
}

#[starknet::contract]
pub mod InvoicePayments {
    use core::num::traits::Zero;
    use starknet::storage::{Map, StorageMapReadAccess, StorageMapWriteAccess, StoragePointerReadAccess, StoragePointerWriteAccess};
    use starknet::{ContractAddress, get_caller_address};
    use super::{IERC20Dispatcher, IERC20DispatcherTrait};

    #[storage]
    struct Storage {
        token: ContractAddress,
        // Keyed by all three, so a tiny payment, or one to another wallet, can't use up an invoice's
        // reference and block the real payment.
        payers: Map<(ContractAddress, u256, felt252), ContractAddress>,
    }

    #[event]
    #[derive(Drop, starknet::Event)]
    pub enum Event {
        InvoicePaid: InvoicePaid,
    }

    #[derive(Drop, starknet::Event)]
    pub struct InvoicePaid {
        #[key]
        pub reference: felt252,
        #[key]
        pub merchant: ContractAddress,
        #[key]
        pub payer: ContractAddress,
        pub token: ContractAddress,
        pub amount: u256,
    }

    #[constructor]
    fn constructor(ref self: ContractState, token: ContractAddress) {
        assert(token.is_non_zero(), 'TOKEN_ZERO');
        self.token.write(token);
    }

    #[abi(embed_v0)]
    impl InvoicePaymentsImpl of super::IInvoicePayments<ContractState> {
        fn pay(ref self: ContractState, merchant: ContractAddress, amount: u256, reference: felt252) {
            let payer = get_caller_address();
            assert(payer.is_non_zero(), 'PAYER_ZERO');
            assert(merchant.is_non_zero(), 'MERCHANT_ZERO');
            assert(payer != merchant, 'PAYER_IS_MERCHANT');
            assert(amount.is_non_zero(), 'AMOUNT_ZERO');
            assert(reference.is_non_zero(), 'REFERENCE_ZERO');
            let key = (merchant, amount, reference);
            assert(self.payers.read(key).is_zero(), 'ALREADY_PAID');
            // Written before the token is called, so a call back in here can't pay twice.
            self.payers.write(key, payer);
            let token = self.token.read();
            assert(IERC20Dispatcher { contract_address: token }.transfer_from(payer, merchant, amount), 'TRANSFER_FAILED');
            self.emit(InvoicePaid { reference, merchant, payer, token, amount });
        }

        fn payer_of(self: @ContractState, merchant: ContractAddress, amount: u256, reference: felt252) -> ContractAddress {
            self.payers.read((merchant, amount, reference))
        }

        fn token(self: @ContractState) -> ContractAddress {
            self.token.read()
        }
    }
}

#[cfg(test)]
mod tests;
