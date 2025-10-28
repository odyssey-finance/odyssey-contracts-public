// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {IEntryPoint} from "kernel/interfaces/IEntryPoint.sol";
import {IKernel, IKernelFactory} from "src/interfaces/external/IKernel.sol";
import {IValidator} from "kernel/interfaces/IERC7579Modules.sol";
import {IDelegationManager} from "src/interfaces/external/IMetaMask.sol";

// addresses which are same across all supported networks
library Addresses {
    // ERC-4337
    IEntryPoint constant ENTRYPOINT = IEntryPoint(0x0000000071727De22E5E9d8BAf0edAc6f37da032); // v0.7

    // Kernel
    // IValidator constant ECDSA_VALIDATOR = IValidator(0x845ADb2C711129d4f3966735eD98a9F09fC4cE57); // v3.2 and v3.1
    // IKernel constant KERNEL = IKernel(0xD830D15D3dc0C269F3dBAa0F3e8626d33CFdaBe1); // v3.2
    // IKernelFactory constant KERNEL_FACTORY = IKernelFactory(0x7a1dBAB750f12a90EB1B60D2Ae3aD17D4D81EfFe); // v3.2

    IValidator constant ECDSA_VALIDATOR = IValidator(0x845ADb2C711129d4f3966735eD98a9F09fC4cE57); // since v3.1
    IKernel constant KERNEL = IKernel(0xd6CEDDe84be40893d153Be9d467CD6aD37875b28); // v3.3
    IKernelFactory constant KERNEL_FACTORY = IKernelFactory(0x2577507b78c2008Ff367261CB6285d44ba5eF2E9); // v3.3

    // MetaMask DeleGator (Refs: https://github.com/MetaMask/delegation-framework/blob/main/documents/Deployments.md)
    address constant METAMASK_DELEGATOR_IMPL = 0x63c0c19a282a1B52b07dD5a65b58948A07DAE32B; // v1.3.0
    IDelegationManager constant DELEGATION_MANAGER = IDelegationManager(0xdb9B1e94B5b69Df7e401DDbedE43491141047dB3); // v1.3.0
}
