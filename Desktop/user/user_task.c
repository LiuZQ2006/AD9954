#include "user_task.h"

uint8_t CFR1_DATA[4]={0x02,0x00, 0x00,0x00};
uint8_t CFR2_DATA[3]={0x00, 0x00, 0xA4};
uint8_t ASF_DATA[2]={0x20, 0x00};
uint8_t FTWO_DATA[4]={0x00, 0xA3, 0xD7, 0x0A};
uint32_t TRUE_FREQUENCY=0;
uint8_t mid_adress;


void AD9954_UPDATE(void)
{
	HAL_GPIO_WritePin(GPIOB, UPD_Pin, GPIO_PIN_SET);
	HAL_Delay(5);
	HAL_GPIO_WritePin(GPIOB, UPD_Pin, GPIO_PIN_RESET);
}
void AD9954_CFR2_SET(void)
{
	mid_adress=CFR2_ADRRES;
	HAL_GPIO_WritePin(GPIOB, CS_Pin, GPIO_PIN_RESET);
	HAL_SPI_Transmit(&hspi1,&mid_adress,1,50);
	HAL_SPI_Transmit(&hspi1,CFR2_DATA,3,50);
	HAL_GPIO_WritePin(GPIOB, CS_Pin, GPIO_PIN_SET);
	AD9954_UPDATE();
	mid_adress=0;
}
void AD9954_CFR1_SET(void)
{
	mid_adress=CFR1_ADRRES;
	HAL_GPIO_WritePin(GPIOB, CS_Pin, GPIO_PIN_RESET);
	HAL_SPI_Transmit(&hspi1,&mid_adress,1,50);
	HAL_SPI_Transmit(&hspi1,CFR1_DATA,4,50);
	HAL_GPIO_WritePin(GPIOB, CS_Pin, GPIO_PIN_SET);
	AD9954_UPDATE();
	mid_adress=0;
}
void AD9954_init(void)
{
	  HAL_GPIO_WritePin(RST_GPIO_Port, RST_Pin, GPIO_PIN_SET);
		HAL_Delay(5);
	  HAL_GPIO_WritePin(RST_GPIO_Port, RST_Pin, GPIO_PIN_RESET);
		AD9954_CFR2_SET();
		AD9954_CFR1_SET();
		HAL_Delay(5);
}
void ASF_CHANGE_DATA(uint16_t hope_peak)
{
	uint16_t ASF_VALUE;
	ASF_VALUE=(uint16_t)(hope_peak/520.0*16383);
	ASF_DATA[0]=(ASF_VALUE>>8);
	ASF_DATA[1]=(ASF_VALUE);
}
void FTWO_SET_FREQUENCY(uint32_t hope_frequency)
{
	uint32_t FTW_VALUE=0;
	TRUE_FREQUENCY=hope_frequency;
	FTW_VALUE=(uint32_t)((TRUE_FREQUENCY*FTW_FRE_CHANGE_OBJ)/SYSTEM_CLOCK);
	FTWO_DATA[0]=(FTW_VALUE>>24);
	FTWO_DATA[1]=(FTW_VALUE>>16);
	FTWO_DATA[2]=(FTW_VALUE>>8);
	FTWO_DATA[3]=(FTW_VALUE);
}
void AD9954_ASF_SET(void)
{
	mid_adress=ASF_ADRRES;
	HAL_GPIO_WritePin(GPIOB, CS_Pin, GPIO_PIN_RESET);
	HAL_SPI_Transmit(&hspi1,&mid_adress,1,50);
	HAL_SPI_Transmit(&hspi1,ASF_DATA,2,50);
	HAL_GPIO_WritePin(GPIOB, CS_Pin, GPIO_PIN_SET);
	mid_adress=0;
}
void AD9954_FTWO_SET(void)
{
	mid_adress=FTW0_ADRRES;
	HAL_GPIO_WritePin(GPIOB, CS_Pin, GPIO_PIN_RESET);
	HAL_SPI_Transmit(&hspi1,&mid_adress,1,50);
	HAL_SPI_Transmit(&hspi1,FTWO_DATA,4,50);
	HAL_GPIO_WritePin(GPIOB, CS_Pin, GPIO_PIN_SET);
	mid_adress=0;
}
void GENERATE(void)
{
	AD9954_ASF_SET();
	AD9954_FTWO_SET();
	AD9954_UPDATE();
}
