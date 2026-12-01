export const CREATE3_SALT_PREFIX = 'finance.odyssey'

export const deployTag = {
  CORE: 'core',
  COMPONENTS: 'components',
  FEE_POLICIES: 'feePolicies',
  STRATEGIES: 'strategies',
  MOCKS: 'mocks',
  EXECUTORS: 'executors',
}

// Core
export const POSITION_REGISTRY = 'PositionRegistry'
export const LOOPR_FACTORY = 'LooprFactory'

// Components
export const AAVE_V3 = 'AaveV3'
export const AJNA = 'Ajna'
export const COMPOUND_V2 = 'CompoundV2'
export const COMPOUND_V3 = 'CompoundV3'
export const SYNTH = 'Synth'
export const VESPER = 'Vesper'
export const SWAP_AGGREGATOR = 'SwapAggregator'
export const MORPHO = 'Morpho'
export const ERC4626 = 'ERC4626'
export const LAYER_BANK = 'LayerBank'
export const EULER_V2 = 'EulerV2'

// Components (Flash loan)
export const AAVE_V3_FLASH_LOAN = 'AaveV3FlashLoan'
export const DYDX_FLASH_LOAN = 'DyDxFlashLoan'
export const MORPHO_FLASH_LOAN = 'MorphoFlashLoan'
export const UNISWAP_V2_FLASH_LOAN = 'UniswapV2FlashLoan'
export const BALANCER_FLASH_LOAN = 'BalancerFlashLoan'

// FeePolicies (contracts)
export const APY_TIERED_FEE_POLICY = 'ApyTieredFeePolicy'
export const FLAT_DEPOSIT_FEE_POLICY = 'FlatDepositFeePolicy'
export const ZEROED_FEE_POLICY = 'ZeroedFeePolicy'
export const PERFORMANCE_FEE_POLICY = 'PerformanceFeePolicy'
export const PROTOCOL_TIERED_FEE_POLICY = 'ProtocolTieredFeePolicy'

// FeePolicies (aliases)
export const APY_TIERED_FEE_POLICY_600_5_5 = 'ApyTieredFeePolicy_600_5_5'
export const APY_TIERED_FEE_POLICY_1000_5_5 = 'ApyTieredFeePolicy_1000_5_5'
export const PERFORMANCE_FEE_POLICY_600_5_5 = 'PerformanceFeePolicy_600_5_5'
export const PERFORMANCE_FEE_POLICY_1000_5_5 = 'PerformanceFeePolicy_1000_5_5'
export const PROTOCOL_TIERED_FEE_POLICY_5_5 = 'ProtocolTieredFeePolicy_5_5'

export const APY_TIERED_FEE_POLICY_600_0_0 = 'ApyTieredFeePolicy_600_0_0'
export const APY_TIERED_FEE_POLICY_1000_0_0 = 'ApyTieredFeePolicy_1000_0_0'
export const PERFORMANCE_FEE_POLICY_600_0_0 = 'PerformanceFeePolicy_600_0_0'
export const PERFORMANCE_FEE_POLICY_1000_0_0 = 'PerformanceFeePolicy_1000_0_0'
export const PROTOCOL_TIERED_FEE_POLICY_0_0 = 'ProtocolTieredFeePolicy_0_0'

// Strategies
export const AAVE_V3_BORROW_STRATEGY = 'AaveV3BorrowStrategy'
export const AJNA_BORROW_STRATEGY = 'AjnaBorrowStrategy'
export const COMPOUND_V2_BORROW_STRATEGY = 'CompoundV2BorrowStrategy'
export const COMPOUND_V2_VESPER_STRATEGY = 'CompoundV2VesperStrategy'
export const COMPOUND_V3_BORROW_STRATEGY = 'CompoundV3BorrowStrategy'
export const COMPOUND_V3_VESPER_STRATEGY = 'CompoundV3VesperStrategy'
export const SYNTH_STRATEGY = 'SynthStrategy'
export const MORPHO_STRATEGY = 'MorphoBorrowStrategy'
export const ERC4626_STRATEGY = 'ERC4626Strategy'
export const LAYER_BANK_BORROW_STRATEGY = 'LayerBankBorrowStrategy'
export const EULER_V2_BORROW_STRATEGY = 'EulerV2BorrowStrategy'

// Flash Loan Executors
export const FLASH_LOAN_ERC7579_EXECUTOR = 'FlashLoanERC7579Executor'
export const FLASH_LOAN_ERC7710_EXECUTOR = 'FlashLoanERC7710Executor'

// Advanced Transactions Executors
export const CALL_ORDER_ERC7579_EXECUTOR = 'CallOrderERC7579Executor'
export const SWAP_ORDER_ERC7579_EXECUTOR = 'SwapOrderERC7579Executor'
export const CALL_ORDER_ERC7710_EXECUTOR = 'CallOrderERC7710Executor'
export const SWAP_ORDER_ERC7710_EXECUTOR = 'SwapOrderERC7710Executor'

export const Nonces = {
  [AAVE_V3]: 3,
  [AJNA]: 2,
  [COMPOUND_V2]: 2,
  [COMPOUND_V3]: 2,
  [SYNTH]: 2,
  [VESPER]: 2,
  [SWAP_AGGREGATOR]: 5,
  [MORPHO]: 3,
  [ERC4626]: 2,
  [LAYER_BANK]: 2,
  [EULER_V2]: 1,
  [AAVE_V3_FLASH_LOAN]: 4,
  [DYDX_FLASH_LOAN]: 3,
  [MORPHO_FLASH_LOAN]: 3,
  [UNISWAP_V2_FLASH_LOAN]: 3,
  [BALANCER_FLASH_LOAN]: 2,
  [AAVE_V3_BORROW_STRATEGY]: 10,
  [AJNA_BORROW_STRATEGY]: 8,
  [COMPOUND_V2_BORROW_STRATEGY]: 8,
  [COMPOUND_V2_VESPER_STRATEGY]: 8,
  [COMPOUND_V3_BORROW_STRATEGY]: 8,
  [COMPOUND_V3_VESPER_STRATEGY]: 8,
  [SYNTH_STRATEGY]: 8,
  [MORPHO_STRATEGY]: 8,
  [ERC4626_STRATEGY]: 8,
  [LAYER_BANK_BORROW_STRATEGY]: 8,
  [EULER_V2_BORROW_STRATEGY]: 4,
  [FLASH_LOAN_ERC7579_EXECUTOR]: 5,
  [FLASH_LOAN_ERC7710_EXECUTOR]: 4,
  [CALL_ORDER_ERC7579_EXECUTOR]: 2,
  [SWAP_ORDER_ERC7579_EXECUTOR]: 2,
  [CALL_ORDER_ERC7710_EXECUTOR]: 2,
  [SWAP_ORDER_ERC7710_EXECUTOR]: 2,
  [LOOPR_FACTORY]: 2,
}
