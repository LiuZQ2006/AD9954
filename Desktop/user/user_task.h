#ifndef User_Task_H
#define User_Task_H

//include 
#include "spi.h"
#include "gpio.h"
#include "AD9954_DEfine.h"
//变量

//函数
void AD9954_UPDATE(void);
void AD9954_CFR2_SET(void);
void AD9954_CFR1_SET(void);
void AD9954_init(void);
void ASF_CHANGE_DATA(uint16_t hope_peak);					// 设置幅度
void FTWO_SET_FREQUENCY(uint32_t hope_frequency);	// 设置频率
void AD9954_ASF_SET(void); 					
void AD9954_FTWO_SET(void);					
void GENERATE(void);

#endif
