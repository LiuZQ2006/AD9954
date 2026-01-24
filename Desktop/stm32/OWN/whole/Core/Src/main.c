/* USER CODE BEGIN Header */
/**
  ******************************************************************************
  * @file           : main.c
  * @brief          : Main program body
  ******************************************************************************
  * @attention
  *
  * Copyright (c) 2026 STMicroelectronics.
  * All rights reserved.
  *
  * This software is licensed under terms that can be found in the LICENSE file
  * in the root directory of this software component.
  * If no LICENSE file comes with this software, it is provided AS-IS.
  *
  ******************************************************************************
  */
/* USER CODE END Header */
/* Includes ------------------------------------------------------------------*/
#include "main.h"
#include "dac.h"
#include "dma.h"
#include "spi.h"
#include "tim.h"
#include "gpio.h"

/* Private includes ----------------------------------------------------------*/
/* USER CODE BEGIN Includes */
#include "math.h"
/* USER CODE END Includes */

/* Private typedef -----------------------------------------------------------*/
/* USER CODE BEGIN PTD */

/* USER CODE END PTD */

/* Private define ------------------------------------------------------------*/
/* USER CODE BEGIN PD */
#ifndef M_PI
#define M_PI 3.14159265358979323846
#endif

#define SAMPLE_RATE        (14000000.0f)     // 采样率
#define SIM_LEN  			((int)(SAMPLE_RATE / freq));      // 点的个数
#define IIR_ORDER    (2)         // IIR??????,??????(2nd-order)
/* USER CODE END PD */

/* Private macro -------------------------------------------------------------*/
/* USER CODE BEGIN PM */
typedef struct {
    int N;
    float a[IIR_ORDER + 1];
    float b[IIR_ORDER + 1];
    float w[IIR_ORDER];          // DF2T ????
} IIRFilter;

static inline float iir_process(IIRFilter *f, float x);

void butterworth_lp_2nd(double fc, double fs, double *a, double *b);

void saw_init(float  SIG_FREQ_HZ,float SIG_AM);

static void iir_init(IIRFilter *f, const float *b, const float *a);

/* USER CODE END PM */

/* Private variables ---------------------------------------------------------*/

/* USER CODE BEGIN PV */

float x=0;

float  freq = 10000.0f;      // 波的hz
float am_peak    =  3.0f;      // 波的振幅
	 uint16_t Point;
uint16_t y[4096];
	IIRFilter filt; 
/* USER CODE END PV */

/* Private function prototypes -----------------------------------------------*/
void SystemClock_Config(void);
/* USER CODE BEGIN PFP */

/* USER CODE END PFP */

/* Private user code ---------------------------------------------------------*/
/* USER CODE BEGIN 0 */

/* USER CODE END 0 */

/**
  * @brief  The application entry point.
  * @retval int
  */
int main(void)
{

  /* USER CODE BEGIN 1 */
		Point =SIM_LEN;
	 float a[3]={1.000000, -1.993653, 0.993673}, b[3]={0.000005, 0.000010, 0.000005};
  /* USER CODE END 1 */

  /* MCU Configuration--------------------------------------------------------*/

  /* Reset of all peripherals, Initializes the Flash interface and the Systick. */
  HAL_Init();

  /* USER CODE BEGIN Init */

  /* USER CODE END Init */

  /* Configure the system clock */
  SystemClock_Config();

  /* USER CODE BEGIN SysInit */

  /* USER CODE END SysInit */

  /* Initialize all configured peripherals */
  MX_GPIO_Init();
  MX_DMA_Init();
  MX_TIM1_Init();
  MX_DAC_Init();
  MX_SPI2_Init();
  MX_TIM6_Init();
  /* USER CODE BEGIN 2 */
	iir_init(&filt, b,a);
		saw_init(freq,am_peak);
	HAL_DAC_Start_DMA( &hdac, DAC_CHANNEL_2, (uint32_t*)y,Point,DAC_ALIGN_12B_R);
	HAL_TIM_Base_Start(&htim6); 
  /* USER CODE END 2 */

  /* Infinite loop */
  /* USER CODE BEGIN WHILE */
  while (1)
  {
    /* USER CODE END WHILE */

    /* USER CODE BEGIN 3 */
  }
  /* USER CODE END 3 */
}

/**
  * @brief System Clock Configuration
  * @retval None
  */
void SystemClock_Config(void)
{
  RCC_OscInitTypeDef RCC_OscInitStruct = {0};
  RCC_ClkInitTypeDef RCC_ClkInitStruct = {0};

  /** Configure the main internal regulator output voltage
  */
  __HAL_RCC_PWR_CLK_ENABLE();
  __HAL_PWR_VOLTAGESCALING_CONFIG(PWR_REGULATOR_VOLTAGE_SCALE1);

  /** Initializes the RCC Oscillators according to the specified parameters
  * in the RCC_OscInitTypeDef structure.
  */
  RCC_OscInitStruct.OscillatorType = RCC_OSCILLATORTYPE_HSI;
  RCC_OscInitStruct.HSIState = RCC_HSI_ON;
  RCC_OscInitStruct.HSICalibrationValue = RCC_HSICALIBRATION_DEFAULT;
  RCC_OscInitStruct.PLL.PLLState = RCC_PLL_ON;
  RCC_OscInitStruct.PLL.PLLSource = RCC_PLLSOURCE_HSI;
  RCC_OscInitStruct.PLL.PLLM = 8;
  RCC_OscInitStruct.PLL.PLLN = 168;
  RCC_OscInitStruct.PLL.PLLP = RCC_PLLP_DIV2;
  RCC_OscInitStruct.PLL.PLLQ = 4;
  if (HAL_RCC_OscConfig(&RCC_OscInitStruct) != HAL_OK)
  {
    Error_Handler();
  }

  /** Initializes the CPU, AHB and APB buses clocks
  */
  RCC_ClkInitStruct.ClockType = RCC_CLOCKTYPE_HCLK|RCC_CLOCKTYPE_SYSCLK
                              |RCC_CLOCKTYPE_PCLK1|RCC_CLOCKTYPE_PCLK2;
  RCC_ClkInitStruct.SYSCLKSource = RCC_SYSCLKSOURCE_PLLCLK;
  RCC_ClkInitStruct.AHBCLKDivider = RCC_SYSCLK_DIV1;
  RCC_ClkInitStruct.APB1CLKDivider = RCC_HCLK_DIV4;
  RCC_ClkInitStruct.APB2CLKDivider = RCC_HCLK_DIV2;

  if (HAL_RCC_ClockConfig(&RCC_ClkInitStruct, FLASH_LATENCY_5) != HAL_OK)
  {
    Error_Handler();
  }
}

/* USER CODE BEGIN 4 */
static inline float iir_process(IIRFilter *f, float x)
{
    const int N = f->N;
    float y = f->b[0] * x + f->w[0];

    for (int i = 0; i < N - 1; i++) {
        f->w[i] = f->w[i + 1] + f->b[i + 1] * x - f->a[i + 1] * y;
    }
    f->w[N - 1] = f->b[N] * x - f->a[N] * y;

    return y;
}

void saw_init(float  freq,float am_peak)
{
	Point =100000/freq;
	x=0;
	HAL_TIM_Base_Stop(&htim6);
	htim6.Instance->ARR = 10-1;
	HAL_TIM_Base_Start(&htim6);

	float step = (am_peak / 3.3f) * 4095.0f / (Point / 2);

for(int n = 0; n < Point; n++)
{
    if(n < Point/2)
        x += step;
    else
        x -= step;

    if(x < 0) x = 0;
    if(x > 4095) x = 4095;

    y[n] =x;
}
	y[Point-1] = y[0];

}
static void iir_init(IIRFilter *f, const float *b, const float *a)
{
    f->N = IIR_ORDER;

    for (int i = 0; i <= f->N; i++) {
        f->a[i] = a[i];
        f->b[i] = b[i];
    }
    for (int i = 0; i < f->N; i++) {
        f->w[i] = 0.0f;
    }

    /* ???:?? a[0]=1 */
    if (fabsf(f->a[0] - 1.0f) > 1e-12f) {
        float a0 = f->a[0];
        for (int i = 0; i <= f->N; i++) {
            f->a[i] /= a0;
            f->b[i] /= a0;
        }
    }
}

/* USER CODE END 4 */

/**
  * @brief  This function is executed in case of error occurrence.
  * @retval None
  */
void Error_Handler(void)
{
  /* USER CODE BEGIN Error_Handler_Debug */
  /* User can add his own implementation to report the HAL error return state */
  __disable_irq();
  while (1)
  {
  }
  /* USER CODE END Error_Handler_Debug */
}
#ifdef USE_FULL_ASSERT
/**
  * @brief  Reports the name of the source file and the source line number
  *         where the assert_param error has occurred.
  * @param  file: pointer to the source file name
  * @param  line: assert_param error line source number
  * @retval None
  */
void assert_failed(uint8_t *file, uint32_t line)
{
  /* USER CODE BEGIN 6 */
  /* User can add his own implementation to report the file name and line number,
     ex: printf("Wrong parameters value: file %s on line %d\r\n", file, line) */
  /* USER CODE END 6 */
}
#endif /* USE_FULL_ASSERT */?????iir????????????? 